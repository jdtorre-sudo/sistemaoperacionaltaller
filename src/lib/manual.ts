// Manual de usuario "fácil": fichas cortas por tema, con flujo gráfico, pasos y consejos. Cada ficha dice qué roles la ven.
import type { Rol } from './tipos'

export interface Ficha {
  id: string; titulo: string; icono: string; roles: Rol[] | 'todos'; ruta?: string
  para: string                 // ¿para qué sirve? (una frase)
  flujo?: string[]             // diagrama de pasos (se dibuja con flechas)
  pasos: string[]              // cómo se hace, cortito
  ojo?: string[]               // consejos y reglas importantes
}
export interface Grupo { titulo: string; icono: string; fichas: Ficha[] }

const JEFES: Rol[] = ['maestro', 'gerente', 'supervisor']

export const MANUAL: Grupo[] = [
  { titulo: 'Lo básico', icono: 'fa-graduation-cap', fichas: [
    { id: 'ingreso', titulo: 'Entrar al sistema', icono: 'fa-right-to-bracket', roles: 'todos',
      para: 'Cada persona entra con su usuario y su contraseña. El menú muestra solo lo que usted puede usar.',
      flujo: ['Abrir la app', 'Usuario y contraseña', 'Ingresar', 'Inicio: botones de cápsulas'],
      pasos: ['Abra la dirección del sistema (o el ícono instalado en su celular).', 'Escriba su usuario (ej. cmora) y su contraseña.', 'Toque Ingresar.', 'En el Inicio toque el botón de la cápsula a la que quiere ir (o búsquela).', 'Para volver: botón ⠿ Inicio de arriba. También está el menú de la izquierda (en celular, ☰).'],
      ojo: ['Si olvidó la contraseña, pídale al maestro que la cambie.', 'Cambiar su contraseña: toque su círculo con iniciales (arriba a la derecha) → Mi cuenta. Le pide la actual.', 'Nadie puede ver su contraseña, ni el maestro.', 'En computadora, « oculta el menú de la izquierda para tener más espacio; ☰ lo vuelve a mostrar.', 'Para instalarlo en el celular: menú del navegador → “Agregar a pantalla de inicio”.'] },
    { id: 'reglas', titulo: 'Tres reglas de oro', icono: 'fa-star', roles: 'todos',
      para: 'Así funciona todo el sistema.',
      flujo: ['Nada se borra', 'Se anula con motivo', 'Queda registrado quién lo hizo'],
      pasos: ['Si se equivocó, use “Anular” y escriba por qué.', 'Cada cambio queda con su nombre, la fecha y la hora.', 'Lo que usted no puede hacer, el sistema no se lo muestra o le explica quién lo hace.'] },
    { id: 'senal', titulo: 'Sin señal', icono: 'fa-wifi', roles: ['supervisor', 'controlista', 'tecnico', 'lider_taller', 'maestro', 'gerente'],
      para: 'Las actas, las OT y las revisiones se pueden hacer sin internet.',
      flujo: ['Sin señal', 'Se guarda en el equipo', 'Vuelve la señal', 'Se envía solo'],
      pasos: ['Trabaje normal.', 'Arriba verá “SIN SEÑAL” y “N POR ENVIAR”.', 'Cuando vuelva la señal se envía solo. No lo haga dos veces.'] },
    { id: 'horas', titulo: 'Cómo leer las horas', icono: 'fa-clock', roles: 'todos',
      para: 'Las horas se muestran como un reloj.',
      flujo: ['1:20 h', '= 1 hora y 20 minutos'],
      pasos: ['0:30 = media hora. 1:30 = una hora y media.', 'Al escribir horas extras puede poner 1,5 y el sistema muestra 1:30.'] },
    { id: 'fotos', titulo: 'Tomar fotos', icono: 'fa-camera', roles: ['maestro', 'gerente', 'supervisor', 'lider_taller', 'tecnico', 'bodega', 'compras', 'controlista'],
      para: 'Las fotos quedan guardadas con la OT, la compra, el acta o la unidad, para tener evidencia.',
      flujo: ['Agregar foto', 'Cámara del celular', 'Se sube sola', 'Miniatura en pantalla'],
      pasos: ['Toque el recuadro “Agregar foto” (ícono de cámara).', 'Tome la foto o elíjala de la galería (puede elegir varias).', 'Espere la miniatura: ya quedó guardada.', 'Toque una miniatura para verla en grande.'],
      ojo: ['Dónde hay fotos: recepción de la OT, antes y después de los trabajos, repuesto retirado, llantas, compras y reparaciones, actas, parados, rescates, ficha de la unidad, revisión de cuadrilla y comprobantes de caja chica.', 'Bodega: tome la foto de la pieza vieja antes de entregar la nueva.', 'Las fotos necesitan internet para subir.'] },
    { id: 'manual', titulo: 'Este manual', icono: 'fa-book-open', roles: 'todos',
      para: 'Siempre está en el menú “Manual”. Lo puede imprimir o guardar en PDF.',
      pasos: ['Menú → Manual.', 'Botón “Imprimir / PDF” para tenerlo en papel.'] }
  ] },

  { titulo: 'Órdenes de trabajo', icono: 'fa-clipboard-list', fichas: [
    { id: 'ot_abrir', titulo: 'Abrir una OT', icono: 'fa-plus', roles: JEFES, ruta: '/ot/nueva',
      para: 'Toda unidad que entra al taller necesita su orden de trabajo (OT).',
      flujo: ['Unidad llega', 'Nueva OT', 'Km y combustible', 'Checklist y daños', 'Lo que pide el chofer', 'OT abierta'],
      pasos: ['Órdenes de trabajo → Nueva OT.', 'Busque la unidad por código o placa.', 'Escriba el km (no puede ser menor al último) y el combustible.', 'Marque el checklist (botón “Marcar todo OK” y corrija lo distinto) y los daños en el dibujo.', 'Escriba lo que pide el chofer, una línea por pedido.', 'Toque Abrir orden de trabajo.'],
      ojo: ['Una unidad no puede tener dos OT abiertas.', 'Ponga la fecha de Compromiso (cuándo se entrega). Si no, se esperan 3 días.'] },
    { id: 'ot_segmentos', titulo: 'Las partes de la OT', icono: 'fa-layer-group', roles: [...JEFES, 'lider_taller', 'tecnico', 'bodega'],
      para: 'La OT está dividida en segmentos numerados; cada uno lo llena quien corresponde.',
      flujo: ['1 Recepción', '2 Chofer', '3 Hallazgos', '4 Mecánica', '5 Soldadura', '6 Repuestos', '7 Terceros', '8 Observaciones', '✓ Cierre'],
      pasos: ['Toque un segmento para abrirlo.', 'El número de la derecha le dice cuántas cosas tiene.', 'Imprimir OT: en el segmento de cierre.'] },
    { id: 'ot_trabajos', titulo: 'Registrar trabajos (cápsulas)', icono: 'fa-table-cells-large', roles: [...JEFES, 'lider_taller'], ruta: '/ambiente/mecanica',
      para: 'Cada trabajo se registra en la cápsula del componente y suma horas estándar al técnico.',
      flujo: ['Cápsula', 'Elemento', 'Intervención', 'Cantidad y técnicos', 'Agregar trabajo'],
      pasos: ['Menú Mecánica o Soldadura → elija la OT.', 'Pestaña Trabajos: toque Inspeccionar en la cápsula.', 'Elija el elemento y la intervención (trae sus horas).', 'Cantidad, complejidad, técnicos y de dónde viene (pedido del chofer, hallazgo o preventivo).', 'AGREGAR TRABAJO.', 'Si la cápsula está bien, toque ✓ (Inspeccionado OK).'],
      ojo: ['Horas = horas del catálogo × cantidad × complejidad.', 'Con varios técnicos se reparte en partes iguales (o el % que usted ponga).', 'El líder de taller solo registra en su taller.'] },
    { id: 'ot_novedades', titulo: 'Imprevistos y no realizados', icono: 'fa-triangle-exclamation', roles: [...JEFES, 'lider_taller'],
      para: 'Si algo demora el trabajo, se registra para que no baje la producción del técnico.',
      flujo: ['Pasó algo', 'NOVEDADES', 'Imprevisto (minutos)', 'Supervisor aprueba ✓', 'Suma al técnico'],
      pasos: ['En el ambiente → pestaña Novedades e indicadores, o botón NOVEDADES.', 'Imprevisto: trabajo, técnico afectado, motivo y minutos.', 'No realizado: trabajo y motivo.', 'El supervisor aprueba o rechaza con ✓ / ✗.'],
      ojo: ['El líder de taller registra, pero solo el supervisor aprueba.'] },
    { id: 'ot_estado', titulo: 'Estados y cierre de la OT', icono: 'fa-flag-checkered', roles: JEFES,
      para: 'La OT avanza por estados hasta que se entrega la unidad.',
      flujo: ['Recepción', 'Diagnóstico', 'Esperando repuestos', 'En reparación', 'Control de calidad', 'Listo', 'Entregado'],
      pasos: ['Cambie el estado arriba en la OT.', 'Control de calidad: lo hace alguien que no trabajó en la OT.', 'Acta de entrega: km, combustible, checklist y firmas.', 'Cierre: cuando todo está en verde, toque Cerrar OT.'],
      ojo: ['No se cierra con trabajos pendientes ni sin acta.'] },
    { id: 'ot_terceros', titulo: 'Trabajos de terceros', icono: 'fa-store', roles: JEFES,
      para: 'Cuando un trabajo se manda a un taller externo.',
      flujo: ['Enviar a tercero', 'Cotizaciones', 'Aprobar', 'En taller externo', 'Retornado', 'Facturado'],
      pasos: ['Segmento 7 → Enviar trabajo a tercero.', 'Agregue cotizaciones (o invite proveedores a cotizar desde su portal).', 'Aprobar la más conveniente.', 'Registre salida, retorno y factura.'],
      ojo: ['El supervisor aprueba hasta $300 y 2 por semana; más, el maestro.'] }
  ] },

  { titulo: 'Técnicos', icono: 'fa-user-gear', fichas: [
    { id: 'tec_trabajos', titulo: 'Mis trabajos y observaciones', icono: 'fa-list-check', roles: ['tecnico'], ruta: '/mis-trabajos',
      para: 'Ver en qué OT está asignado y escribir lo que encontró.',
      flujo: ['Trabajos asignados', 'Ver OT', 'Escribir observación', 'Guardar'],
      pasos: ['Menú Trabajos asignados.', 'Toque Ver OT y observar.', 'Abajo, en Observaciones de técnicos, escriba y guarde.'],
      ojo: ['Solo puede escribir si está asignado a un trabajo de esa OT.', 'Si dice que su usuario no está vinculado, avise al maestro.', 'Las observaciones no se borran: si se equivocó, escriba otra.'] },
    { id: 'tec_produccion', titulo: 'Mi producción', icono: 'fa-chart-line', roles: ['tecnico'], ruta: '/mi-produccion',
      para: 'Cuántas horas estándar lleva en el día, la semana y el período.',
      flujo: ['Trabajos terminados', '+ imprevistos aprobados', '÷ horas presentes', '= su indicador'],
      pasos: ['Menú Producción estándar.', 'Elija día, semana o período 24 a 23.'],
      ojo: ['100 % o más = piso 0; 120 % = piso 1; 150 % = piso 2.', 'Solo cuentan los trabajos que el supervisor marca Terminado.'] },
    { id: 'tec_calendario', titulo: 'Vacaciones y días libres', icono: 'fa-calendar-days', roles: ['tecnico'], ruta: '/mi-calendario',
      para: 'Ver su saldo y pedir vacaciones o días libres.',
      flujo: ['Calendario', 'Solicitar', 'Supervisor aprueba', 'Aparece en su calendario'],
      pasos: ['Menú Calendario y licencias → Solicitar.', 'Elija fechas y tipo.', 'Espere la aprobación.'] },
    { id: 'tec_perfil', titulo: 'Mi perfil, historial y contactos', icono: 'fa-id-card', roles: ['tecnico'], ruta: '/perfil',
      para: 'Sus datos, los trabajos que hizo y los teléfonos del taller.',
      pasos: ['Perfil: puede cambiar su teléfono y contacto de emergencia.', 'Historial de trabajos: filtre por fechas.', 'Contactos: llamar o WhatsApp a sus compañeros.'] },
    { id: 'tec_rescate', titulo: 'Mis rescates', icono: 'fa-truck-medical', roles: ['tecnico'], ruta: '/rescates',
      para: 'Cuando sale a auxiliar una unidad varada.',
      flujo: ['Salida', 'Llegada', 'Diagnóstico', 'Trabajo', 'Solucionado o remolque', 'Regreso'],
      pasos: ['Menú Mis rescates → abra el rescate.', 'Escriba la bitácora en cada momento.'] }
  ] },

  { titulo: 'Bodega', icono: 'fa-boxes-stacked', fichas: [
    { id: 'bod_despacho', titulo: 'Despachar repuestos a una OT', icono: 'fa-dolly', roles: ['bodega', 'maestro', 'gerente'], ruta: '/bodega',
      para: 'Lo que sale de bodega para una OT queda solo en el kardex.',
      flujo: ['Bodega · OT abiertas', 'Elegir OT', 'Despachar repuesto', 'Artículo y cantidad', 'Técnico que retira', 'Sale del kardex'],
      pasos: ['Menú Bodega · OT abiertas → toque la OT.', 'Despachar repuesto: busque por código o nombre.', 'Cantidad, técnico y trabajo al que va.', 'Guardar.'],
      ojo: ['No deja despachar si no hay saldo.', 'Devolución a bodega: botón ↺ (no necesita aprobación).', 'Corregir o anular un despacho queda por aprobar del maestro.'] },
    { id: 'bod_kardex', titulo: 'Inventario (kardex)', icono: 'fa-warehouse', roles: ['bodega', 'maestro', 'gerente'], ruta: '/inventarios',
      para: 'Saldos, movimientos, conteos y cierre del mes.',
      flujo: ['Movimientos', 'Conteo a ciegas', 'Aprobación con clave', 'Cierre de mes'],
      pasos: ['Saldo actual: busque el artículo para ver su kardex.', 'Movimientos: ingreso rápido como en Excel.', 'Conteos: se cuenta sin ver el saldo.', 'Mínimo y máximo: Compras → Análisis → marque → Aplicar mín/máx sugerido.'],
      ojo: ['Con el mes cerrado no se registra nada de ese mes.', 'El mín/máx sugerido sale del consumo real: revíselo cada mes.'] },
    { id: 'bod_soldadura', titulo: 'Bodega de soldadura', icono: 'fa-fire-burner', roles: ['bodega', 'lider_taller', ...JEFES], ruta: '/bodega-soldadura',
      para: 'Insumos que pasan de bodega principal a soldadura y lo que soldadura usa.',
      flujo: ['Bodega principal transfiere', 'Soldadura recibe', 'Registra lo usado (OT o general)', 'Lo que sobra se devuelve'],
      pasos: ['Bodega: Transferir desde bodega principal.', 'Líder de soldadura: Registrar lo usado (elija la OT o déjelo como uso general).', 'Devolver a bodega principal lo que no se usó.'] }
  ] },

  { titulo: 'Taller de fricción', icono: 'fa-compact-disc', fichas: [
    { id: 'fr_mandar', titulo: 'Mandar piezas a fricción', icono: 'fa-compact-disc', roles: [...JEFES, 'bodega'], ruta: '/friccion',
      para: 'Zapatas, tambores, discos y embragues que se reconstruyen en casa en vez de comprarlos nuevos.',
      flujo: ['Recibida', 'En proceso', 'Terminada', 'Entregada a la OT o a bodega'],
      pasos: ['Desde la OT: segmento FR → Mandar pieza a fricción.', 'Para stock: Taller de fricción → Recibir pieza (deje la OT vacía).', 'Elija pieza y trabajo, la cantidad y un detalle (ej. zapatas traseras).'],
      ojo: ['Cada envío lleva un número FR-.', 'Si viene de una OT, lo que gasta fricción en insumos suma al costo de esa OT.'] },
    { id: 'fr_tecnico', titulo: 'Si usted es el técnico de fricción', icono: 'fa-user-gear', roles: ['tecnico'], ruta: '/friccion',
      para: 'Al entrar ve directo su taller con las piezas que tiene que reconstruir.',
      flujo: ['Toque la pieza', 'Iniciar', 'Terminada (horas)', 'Bodega la entrega'],
      pasos: ['Toque la pieza de la lista.', 'Iniciar cuando empieza a trabajarla.', 'Terminada al acabar (puede anotar las horas que tomó).', 'Si no tiene arreglo: No se puede reparar y escriba por qué.'],
      ojo: ['Los insumos (bandas, remaches) se los despacha bodega: pídalos ahí.', 'Su sueldo es fijo: las horas sirven para medir, no para pisos.'] },
    { id: 'fr_bodega', titulo: 'Fricción: insumos y entregas', icono: 'fa-dolly', roles: ['bodega', 'maestro', 'gerente'], ruta: '/friccion',
      para: 'Bodega despacha lo que fricción usa y recibe lo que sale reconstruido.',
      flujo: ['Despachar insumos', 'Pieza terminada', 'Entregar', 'A la OT · o entra al kardex'],
      pasos: ['Toque la pieza → escriba el insumo y la cantidad → Despachar (sale del kardex).', 'Cuando esté Terminada → Entregar.', 'A la OT: se entrega al carro. A bodega: entra al kardex en el artículo de la pieza reconstruida.'],
      ojo: ['Un insumo mal despachado: ✕ y vuelve al kardex.', 'Lo que ya entró a bodega no se puede anular.'] },
    { id: 'fr_indicadores', titulo: 'Indicadores de fricción', icono: 'fa-chart-pie', roles: JEFES, ruta: '/friccion/indicadores',
      para: 'Cuántas piezas se reconstruyen, cuánto demoran, cuántas no tienen arreglo y cuánto se ahorra.',
      pasos: ['Taller de fricción → Indicadores; elija las fechas.', 'En Trabajos y precios ponga el precio de la pieza nueva y el artículo del kardex de la reconstruida.'],
      ojo: ['Ahorro = precio de la pieza nueva − insumos usados.', 'Sin precio de nueva no se calcula el ahorro de ese trabajo.'] }
  ] },

  { titulo: 'Compras', icono: 'fa-cart-shopping', fichas: [
    { id: 'com_flujo', titulo: 'Una compra de principio a fin', icono: 'fa-cart-shopping', roles: ['compras', 'maestro', 'gerente'], ruta: '/compras',
      para: 'Todo lo que se compra pasa por aquí.',
      flujo: ['Solicitud', 'Cotizaciones', 'Elegir', 'Aprobación', 'OC Alpwin', 'Recepción', 'Factura XML'],
      pasos: ['Para saber qué pedir: pestaña Análisis: cuánto comprar.', 'La solicitud llega de la OT, de bodega o la crea compras.', 'Agregue una cotización por proveedor (o invítelos a cotizar en el portal).', 'Elija la mejor.', 'Recepción: entra sola a bodega.', 'Factura: cargue el XML y escriba la OC de Alpwin.'],
      ojo: ['Hasta $500 aprueba compras; más, solo el maestro.', 'Servicio de reparación: la pieza entra al kardex cuando vuelve.'] },
    { id: 'com_analisis', titulo: 'Cuánto y cuándo comprar', icono: 'fa-chart-line', roles: ['compras', 'bodega', 'maestro', 'gerente', 'supervisor'], ruta: '/compras/analisis',
      para: 'El sistema calcula qué toca pedir con el consumo real, el tiempo de entrega, lo ya pedido y los mantenimientos próximos.',
      flujo: ['Pedir ahora', 'Revisar cantidad', 'Pedir lo sugerido', 'Solicitud lista'],
      pasos: ['Compras → Análisis: cuánto comprar. Arranca en “Pedir ahora”.', 'Mire el motivo (sin stock, punto de pedido o mantenimientos) y la columna Pedir.', 'Desmarque lo que no quiera y toque Pedir lo sugerido: se arma la solicitud sola.', 'El reloj 🕑 muestra los precios anteriores de cada proveedor.'],
      ojo: ['Lo “Ya pedido” se descuenta: no se pide dos veces.', 'Clase A = donde se va el 80 % de la plata; cuídelos más.', 'Bodega puede “Aplicar mín/máx sugerido” al kardex.', '“¿Cómo se calcula?” explica cada número.'] },
    { id: 'com_pedir', titulo: 'Pedir una compra', icono: 'fa-hand', roles: ['supervisor', 'bodega', 'lider_taller'],
      para: 'Cuando falta un repuesto o servicio.',
      flujo: ['Pedir compra', 'Líneas', 'Justificación', 'Enviar a compras'],
      pasos: ['Desde la OT (segmento 6 → Pedir compra) o desde Bodega.', 'Una línea por artículo (del kardex o descripción libre).', 'Enviar a compras.'] },
    { id: 'com_caja', titulo: 'Caja chica', icono: 'fa-cash-register', roles: ['compras', 'maestro', 'gerente'], ruta: '/compras/caja',
      para: 'Gastos pequeños pagados en efectivo, con fondo de $300.',
      flujo: ['Gasto o vale', 'Comprobante', 'Pedir reposición', 'Maestro aprueba', 'Caja vuelve a $300'],
      pasos: ['Registrar gasto: categoría, comprobante (XML si es factura) y para qué unidad.', 'Si es repuesto o insumo, marque Entra a bodega.', 'Vale: efectivo a alguien; al volver, sus comprobantes + vuelto.', 'Pedir reposición cuando quede poco.'],
      ojo: ['Más de $40 por gasto lo aprueba el maestro.'] },
    { id: 'com_proveedores', titulo: 'Proformas y pendiente por facturar', icono: 'fa-file-invoice', roles: ['compras', 'maestro', 'gerente'],
      para: 'Lo que los proveedores envían desde su portal y lo que falta facturar.',
      pasos: ['Compras → Proformas de proveedores → Vincular a una solicitud o a un tercero.', 'Compras → Pendiente por facturar: lo aprobado que aún no tiene factura.'] }
  ] },

  { titulo: 'Flota y control', icono: 'fa-truck-fast', fichas: [
    { id: 'act_entrega', titulo: 'Entregar una unidad a un chofer', icono: 'fa-key', roles: ['controlista', 'supervisor', 'maestro', 'gerente'], ruta: '/actas',
      para: 'Constancia de cómo se le entrega la unidad. Queda asignada a él.',
      flujo: ['Unidad y chofer', 'Accesorios', 'Llantas', 'Daños', 'Firmas'],
      pasos: ['Actas → Entregar unidad.', 'Km, combustible y motivo.', 'Marcar todo OK y corregir lo distinto.', 'Toque cada llanta (o “Las demás OK”).', 'Marque los daños en el dibujo.', 'Firma del chofer y de la empresa.'] },
    { id: 'act_recepcion', titulo: 'Recibir una unidad', icono: 'fa-truck-ramp-box', roles: ['controlista', 'supervisor', 'maestro', 'gerente'], ruta: '/actas',
      para: 'Se compara con la última entrega: lo que falte queda a nombre del chofer.',
      flujo: ['Recibir unidad', 'Comparar con la entrega', 'Novedades del chofer', 'Firmas', 'Descuentos y hallazgos'],
      pasos: ['Actas → Recibir unidad.', 'Siga los mismos pasos; el sistema muestra cómo estaba en la entrega.', 'Antes de firmar verá el resumen de novedades.'],
      ojo: ['Accesorio perdido = descuento al chofer (lo resuelve el supervisor).', 'Daños y llantas = hallazgos en la OT de la unidad.'] },
    { id: 'cuadrilla', titulo: 'Cuadrilla: revisar unidades sin chofer', icono: 'fa-people-group', roles: ['controlista', ...JEFES], ruta: '/flota/v/cuadrilla',
      para: 'Revisar en sitio las unidades sin chofer y dejar el listado de las listas para asignar.',
      flujo: ['Por atacar', 'Recorrido', 'Revisar en sitio', 'Lista ✓ / No apta ✗', 'Listado para asignar'],
      pasos: ['Supervisor: Por atacar → elegir unidades → Armar recorrido.', 'Controlista: Recorridos → Revisar cada unidad (accesorios, llantas, daños, resultado).', 'Listas para asignación → Imprimir o WhatsApp.'],
      ojo: ['Lista = queda Disponible para asignación.', 'No apta = entra sola a la tabla de parados.'] },
    { id: 'parados', titulo: 'Tabla de parados', icono: 'fa-triangle-exclamation', roles: ['controlista', ...JEFES], ruta: '/flota/v/parados',
      para: 'Las unidades paradas, cuántos días llevan, el atraso y lo que se pierde.',
      flujo: ['Unidad parada', 'Pronóstico y responsable', 'Seguimiento diario', 'Sale de parados'],
      pasos: ['Flota y parados → Tabla de parados → Unidad parada.', 'Tipo de daño, categoría, pronóstico, responsable, repuestos que faltan.', 'Cada día: botón 💬 Seguimiento.', 'Cuando sale: botón 🏁.'],
      ojo: ['Rojo = pasó los días estándar. Amarillo = está por cumplirlos. Verde = a tiempo.', 'Días, atraso y lucro cesante se calculan solos.'] },
    { id: 'ficha', titulo: 'Ficha del vehículo', icono: 'fa-truck', roles: ['controlista', 'bodega', 'compras', 'lider_taller', ...JEFES], ruta: '/flota',
      para: 'Todo de una unidad en una pantalla.',
      pasos: ['Flota y parados → Unidades → toque el código.', 'Ve datos, chofer, ficha técnica (aceite y filtros), OT, paradas, revisiones, actas y costos.'] },
    { id: 'ficha_tecnica', titulo: 'Ficha técnica: aceite y filtros', icono: 'fa-oil-can', roles: ['bodega', 'compras', 'maestro', 'gerente', 'supervisor'], ruta: '/flota/v/fichas',
      para: 'Cuántos litros de aceite y qué filtros lleva cada modelo, para despachar bien y para que Compras calcule lo que piden los mantenimientos.',
      flujo: ['Modelo', 'Litros y filtros', 'Artículo del kardex', 'Lo heredan sus carros'],
      pasos: ['Flota y parados → Fichas técnicas → Llenar (una vez por marca y modelo).', 'Cantidad, especificación (ej. 15W40) y el artículo del kardex.', 'Si el kardex lo maneja en galones, ponga “Cant. kardex” (18 L = 4,75 gal).', 'Muchos modelos a la vez: Descargar plantilla → llenar → Cargar plantilla.', 'Un carro distinto: abra su ficha → Distinto en este carro.'],
      ojo: ['0 = ese modelo no lleva ese componente.', 'La marca y el modelo deben estar escritos igual en todos los vehículos.', 'Compras la puede ver pero no cambiar.'] },
    { id: 'tablero_dia', titulo: 'Atención del día (televisor)', icono: 'fa-tv', roles: [...JEFES, 'lider_taller', 'bodega', 'compras'], ruta: '/tablero-dia',
      para: 'Lo que pasa hoy en el taller, para mostrar a flota propia. Se arma solo.',
      flujo: ['OT del día', 'Llamados', 'Parados', 'Se actualiza cada minuto'],
      pasos: ['Menú Atención del día.', 'Elija ☀ Día o 🌙 Noche.', 'Pantalla completa para el televisor.', 'Supervisor: cambie locación, programa y prioridad ahí mismo.', 'Llamado: registre las unidades llamadas que no llegan.'] },
    { id: 'rescates', titulo: 'Rescates en ruta', icono: 'fa-truck-medical', roles: [...JEFES, 'bodega'], ruta: '/rescates',
      para: 'Auxiliar una unidad varada en ruta.',
      flujo: ['Crear rescate', 'Asignar técnicos', 'Bodega despacha', 'Bitácora', 'Liquidar repuestos', 'Cerrar con horas reales'],
      pasos: ['Supervisor: nuevo rescate y técnicos.', 'Bodega: despacha y al volver liquida (lo no usado regresa).', 'Supervisor: cierra; si necesita taller, se abre la OT.'] }
  ] },

  { titulo: 'Personal y nómina', icono: 'fa-users-gear', fichas: [
    { id: 'asistencia', titulo: 'Asistencia del día', icono: 'fa-user-check', roles: ['supervisor', 'maestro', 'gerente'], ruta: '/personal/asistencia',
      para: 'Quién vino, con qué turno y cuántas horas.',
      flujo: ['Todos presentes', 'Marcar solo lo distinto', 'Guardar asistencia'],
      pasos: ['Gestión de personal → Asistencia del día.', 'Marque faltas, atrasos (con horas) o permisos.', 'Guardar asistencia.'],
      ojo: ['☀ = turno de día y sábados. 🌙 = noche y domingos.', 'Feriado trabajado = +1 día libre.'] },
    { id: 'hx', titulo: 'Horas extras', icono: 'fa-business-time', roles: ['supervisor', 'maestro', 'gerente'], ruta: '/personal/horas_extras',
      para: 'Registrar las horas extras para la nómina.',
      flujo: ['Sugeridas por la asistencia', 'Registrar con motivo', 'Maestro valida', 'Entran a la nómina'],
      pasos: ['Gestión de personal → Horas extras.', 'Arriba aparecen las sugeridas (salió tarde): toque Registrar.', 'Escriba el motivo.'],
      ojo: ['Siempre al 50 %; solo el maestro las pasa al 100 %.', 'Solo las validadas se pagan.'] },
    { id: 'nomina', titulo: 'Nómina del taller', icono: 'fa-money-check-dollar', roles: ['maestro'], ruta: '/nomina',
      para: 'Calcular base, piso, horas extras e incentivos y enviar a RRHH.',
      flujo: ['Esquema de pago', 'Validar horas extras', 'Calcular nómina', 'Revisar', 'Excel RRHH', 'Cerrar'],
      pasos: ['Esquema de pago: base y bonos de cada técnico (una vez).', 'Nómina del período: fechas 24 a 23 → Calcular.', 'Revise y ajuste con motivo si hace falta.', 'Excel para RRHH → Cerrar nómina.'],
      ojo: ['Piso 0 = 100 %, piso 1 = 120 %, piso 2 = 150 % del indicador.'] }
  ] },

  { titulo: 'Ventas y cartera', icono: 'fa-hand-holding-dollar', fichas: [
    { id: 'ventas', titulo: 'Hacer una cotización', icono: 'fa-file-invoice-dollar', roles: ['ventas', 'maestro', 'gerente'], ruta: '/ventas',
      para: 'Cotizar mantenimiento a clientes externos con repuestos y trabajos del sistema.',
      flujo: ['Nueva cotización', 'Cliente y unidad', 'Repuestos y trabajos', 'Descuento', 'Enviar', 'Cliente acepta', 'Guía Syscompsa', 'Finalizada'],
      pasos: ['Ventas → Nueva cotización.', 'Cliente (o + para uno nuevo) y la unidad.', 'Agregue repuestos del kardex, trabajos del catálogo o líneas libres.', 'Si da descuento, no pase del “máx.” que aparece.', 'Guardar → Enviar al cliente → Cotización (PDF).', 'Cuando acepte: Formato para facturación → facturación emite en Alpwin → Registrar factura.'],
      ojo: ['Con descuento, la aprueba el maestro o el gerente antes de enviarse.', 'El precio ya trae la ganancia de cada línea.', 'Para cerrar la venta: Finalizar (guía Syscompsa) → número de guía y el correo al que se reporta para el descuento; se abre su correo con el reporte ya escrito.', 'Una venta finalizada ya no se edita ni se anula.'] },
    { id: 'ventas_aprobar', titulo: 'Aprobar descuentos', icono: 'fa-percent', roles: ['maestro', 'gerente'], ruta: '/ventas',
      para: 'Las cotizaciones con descuento esperan su visto bueno.',
      pasos: ['Ventas → filtro Por aprobar.', 'Abra la cotización: ve el costo y el margen.', 'Aprobar descuento o No aprobar (con motivo).'] },
    { id: 'cartera', titulo: 'Cartera por pagar', icono: 'fa-wallet', roles: ['maestro', 'gerente'], ruta: '/cartera',
      para: 'Qué se debe a proveedores, cuándo vence y qué se paga esta semana.',
      flujo: ['Factura entra sola', 'Retención calculada', 'Programar pago', 'Aprobar plan', 'Registrar pago'],
      pasos: ['Cartera → Facturas: elija las que se pagarán → Programar pago.', 'Planes de pago → Aprobar plan.', 'Cuando el otro departamento pague: Registrar como pagadas con la referencia.', 'Calendario: vea los pagos del mes por color.'],
      ojo: ['A = pagar primero (rojo), B = normal (amarillo), C = puede esperar (gris).'] }
  ] },

  { titulo: 'Proveedores externos', icono: 'fa-handshake', fichas: [
    { id: 'portal', titulo: 'Su portal de proveedor', icono: 'fa-handshake', roles: ['proveedor'], ruta: '/proveedor',
      para: 'Cotizar lo que le pedimos, enviar proformas, informar avances, subir su factura y ver sus pagos.',
      flujo: ['Le invitamos a cotizar', 'Usted cotiza', 'Le adjudicamos', 'Informa avance', 'Sube la factura XML', 'Ve su pago'],
      pasos: ['Pedidos para cotizar → Cotizar: precio por línea.', 'Proforma por su cuenta: si se lo pedimos por teléfono.', 'Si se le adjudica: Informar avance y luego Subir factura (XML).', 'Abajo: Mis facturas y pagos.'],
      ojo: ['Cambiar su contraseña: toque su círculo con iniciales (arriba a la derecha) → Mi cuenta.', 'Usted solo ve lo suyo.'] }
  ] },

  { titulo: 'Administración', icono: 'fa-database', fichas: [
    { id: 'maestros', titulo: 'Maestros y plantillas de Excel', icono: 'fa-database', roles: ['maestro'], ruta: '/maestros',
      para: 'Los catálogos del sistema: vehículos, choferes, técnicos, proveedores, clientes, listas y parámetros.',
      flujo: ['Descargar plantilla', 'Llenar en Excel', 'Cargar plantilla', 'Revisar', 'Guardar'],
      pasos: ['Maestros → elija el catálogo.', 'Uno por uno: Nuevo. Muchos: Descargar plantilla y Cargar plantilla.', 'Vehículos: también con plantilla (se reconocen por el código).', 'Corregir muchos a la vez: Plantilla con los datos actuales → corregir en Excel → Cargar plantilla.', 'Usuarios: también con plantilla; con el código de técnico quedan vinculados.', 'Tarifas: “Misma tarifa para todos” pone una tarifa a todos los técnicos (o solo a una especialidad) desde una fecha.', 'Para encontrar un usuario: busque por nombre, usuario, RUC o proveedor, o filtre por rol y estado.', 'Contraseñas: usted las pone con 🔑. Debajo del usuario se ve si la cambió la persona (en ámbar) o la puso usted, y cuándo. Nadie puede verlas.', 'Para que solo usted cambie contraseñas: Parámetros → permitir_cambio_clave = no.', 'Usuarios de proveedores: el proveedor debe existir antes en Maestros → Proveedores; se reconoce por la columna Proveedor (nombre o RUC), o si está vacía, por el usuario (RUC) o el nombre.', 'Componentes de ficha técnica: qué aceites y filtros se anotan y con qué mantenimiento se cambian.', 'Parámetros compras_…: meses de promedio, días de cobertura, seguridad y entrega.'],
      ojo: ['Lo que ya existe se actualiza, no se duplica.', 'Las celdas vacías no borran lo guardado.', 'Unidad rentada: la columna Cliente es obligatoria; propia: Centro de costo.'] },
    { id: 'tableros', titulo: 'Tableros y reportes', icono: 'fa-chart-pie', roles: JEFES, ruta: '/tableros',
      para: 'Indicadores del taller, producción, mecánica, soldadura, bodega y clientes.',
      pasos: ['Menú Tableros y reportes → pestaña.', 'Elija el período.', 'Botones Excel y PDF.'] }
  ] }
]

export const NOMBRE_ROL_MANUAL: Record<string, string> = {
  maestro: 'Maestro', gerente: 'Gerente de mantenimiento', supervisor: 'Supervisor', lider_taller: 'Líder de taller', tecnico: 'Técnico', bodega: 'Bodega',
  compras: 'Compras', controlista: 'Controlista', ventas: 'Ventas', proveedor: 'Proveedor'
}
export const ve = (f: Ficha, rol: string) => f.roles === 'todos' || (f.roles as string[]).includes(rol)
