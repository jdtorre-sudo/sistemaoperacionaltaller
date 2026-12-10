-- Prueba de la Fase 10 (caja chica dentro de Compras). Antes: reiniciar_bd.sh.
\set ON_ERROR_STOP 1
insert into articulos (id, codigo, nombre, tipo) values ('aaaaaaaa-1010-0000-0000-000000000001', 'GRA01', 'GRASA MULTIUSO', 'CONTABLE');
set role authenticated;

-- El técnico no ve ni usa la caja
set request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
do $$ declare ok boolean := false; begin
  assert (select count(*) from cajas_chicas) = 0, 'el técnico no ve la caja';
  begin perform registrar_gasto_caja('{"categoria":"Insumos","descripcion":"x","total":5}'); exception when others then ok := true; end;
  assert ok, 'el técnico no registra gastos';
end $$;

set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
do $$ declare s jsonb := saldo_caja((select id from cajas_chicas)); begin
  assert (s->>'fondo')::numeric = 300 and (s->>'tope')::numeric = 40 and (s->>'efectivo')::numeric = 300, 'fondo $300, tope $40: ' || s;
  assert (select count(*) from listas_valores where lista = 'categoria_caja_chica' and valor = 'Rescates') = 1, 'Rescates es categoría';
end $$;

-- Gasto normal ligado a una unidad
select registrar_gasto_caja(jsonb_build_object('categoria','Movilización','descripcion','Taxi a retirar repuesto','total',8,'comprobante_tipo','recibo',
  'vehiculo_id',(select id from vehiculos where codigo='DP176')))->>'estado';
-- Insumo: entra al kardex
select registrar_gasto_caja(jsonb_build_object('categoria','Insumos','descripcion','Grasa','total',23,'subtotal',20,'iva',3,'proveedor','Ferretería X',
  'comprobante_numero','001-001-000123','articulo_id','aaaaaaaa-1010-0000-0000-000000000001','cantidad',2,'actualizar_costo',true))->>'entrada_kardex';
reset role;  -- v_costo_caja la leen solo las funciones del sistema, no los usuarios
do $$ begin
  assert (select entrada from movimientos_inventario where origen = 'caja') = 2, 'la grasa entra a bodega';
  assert (select costo from v_costo_caja where vehiculo_id = (select id from vehiculos where codigo='DP176')) = 8, 'el taxi es costo de la unidad (la grasa no: cuenta al despacharla)';
end $$;
-- Nadie edita el movimiento de caja desde el kardex
reset role;
do $$ begin assert (select costo from articulos_costos where articulo_id = 'aaaaaaaa-1010-0000-0000-000000000001') = 10, 'costo sin IVA: 20/2'; end $$;
do $$ declare ok boolean := false; begin
  begin update movimientos_inventario set entrada = 5 where origen = 'caja'; exception when others then ok := true; end;
  assert ok, 'el movimiento de caja chica no se edita en el kardex';
end $$;
set role authenticated;
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';

-- Pasa el tope: queda por aprobar del maestro
select registrar_gasto_caja(jsonb_build_object('categoria','Rescates','descripcion','Grúa pequeña','total',60))->>'estado';
do $$ declare ok boolean := false; begin
  assert (select estado from caja_gastos where total = 60) = 'por_aprobar', 'más de $40 → por aprobar';
  begin perform resolver_gasto_caja((select id from caja_gastos where total = 60), true); exception when others then ok := true; end;
  assert ok, 'compras no aprueba lo que pasa el tope';
  ok := false;
  begin perform generar_reposicion_caja(); exception when others then ok := true; end;
  assert ok, 'no se pide reposición con gastos por aprobar';
  ok := false;
  begin perform registrar_gasto_caja('{"categoria":"Otros","descripcion":"Mucho","total":250}'); exception when others then ok := true; end;
  assert ok, 'no se gasta más del efectivo que hay (quedan 209)';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select resolver_gasto_caja((select id from caja_gastos where total = 60), true, 'Urgente en ruta');

-- Vale: $50 a un técnico; rinde $35 en comprobantes y $15 de vuelto
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select entregar_vale_caja(jsonb_build_object('tecnico_id',(select id from tecnicos where codigo='M01'),'monto',50,'motivo','Comprar pernos'))->>'numero';
do $$ declare s jsonb := saldo_caja((select id from cajas_chicas)); begin
  assert (s->>'efectivo')::numeric = 300 - 8 - 23 - 60 - 50, 'el vale sale del efectivo: ' || s;
  assert (s->>'en_vales')::numeric = 50, 'en vales 50';
end $$;
select registrar_gasto_caja(jsonb_build_object('categoria','Repuestos menores','descripcion','Pernos','total',35,'vale_id',(select id from caja_vales)));
do $$ declare ok boolean := false; begin
  begin perform liquidar_vale_caja((select id from caja_vales), 10); exception when others then ok := true; end;
  assert ok, 'no cuadra: 35 + 10 <> 50';
  ok := false;
  begin perform registrar_gasto_caja(jsonb_build_object('categoria','Otros','descripcion','x','total',20,'vale_id',(select id from caja_vales))); exception when others then ok := true; end;
  assert ok, 'los comprobantes del vale no pasan lo entregado';
end $$;
select liquidar_vale_caja((select id from caja_vales), 15)->>'vuelto';
do $$ declare s jsonb := saldo_caja((select id from cajas_chicas)); begin
  assert (s->>'efectivo')::numeric = 300 - 8 - 23 - 60 - 35, 'volvió el vuelto: ' || s;
  assert (s->>'por_reponer')::numeric = 126, 'por reponer 126';
end $$;

-- Reposición: compras la pide, el maestro la aprueba, se registra el comprobante y la caja vuelve a $300
select generar_reposicion_caja()->>'total';
do $$ declare ok boolean := false; begin
  begin perform registrar_reposicion_caja((select id from caja_reposiciones), 'CE-100'); exception when others then ok := true; end;
  assert ok, 'no se registra sin aprobación del maestro';
  ok := false;
  begin perform anular_gasto_caja((select id from caja_gastos where total = 8), 'error'); exception when others then ok := true; end;
  assert ok, 'un gasto en reposición no se anula';
end $$;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000a1';
select aprobar_reposicion_caja((select id from caja_reposiciones));
set request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
select registrar_reposicion_caja((select id from caja_reposiciones), 'CE-100')->>'efectivo';
do $$ declare s jsonb := saldo_caja((select id from cajas_chicas)); begin
  assert (s->>'efectivo')::numeric = 300 and (s->>'por_reponer')::numeric = 0, 'la caja vuelve a $300: ' || s;
  assert (select count(*) from v_caja_gastos where reposicion_numero is not null) = 4, 'los 4 gastos quedaron en la reposición';
end $$;

-- Anular un gasto con insumo anula la entrada al kardex
select registrar_gasto_caja(jsonb_build_object('categoria','Insumos','descripcion','Grasa otra','total',12,'articulo_id','aaaaaaaa-1010-0000-0000-000000000001','cantidad',1));
select anular_gasto_caja((select id from caja_gastos where total = 12), 'Comprobante duplicado');
do $$ begin
  assert (select count(*) from movimientos_inventario where origen = 'caja' and anulado) = 1, 'la entrada al kardex queda anulada';
  assert (saldo_caja((select id from cajas_chicas))->>'efectivo')::numeric = 300, 'y el efectivo se recupera';
end $$;
reset role;
select 'PRUEBA CAJA CHICA OK';
