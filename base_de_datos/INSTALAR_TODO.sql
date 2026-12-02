-- =====================================================================
-- INSTALAR_TODO.sql · Generado uniendo 001 a 899 en orden. Pegar completo en el
-- SQL Editor de Supabase y presionar RUN. (Los datos de ejemplo van aparte.)
-- Para actualizar una base que YA está en uso, NO use este archivo: pegue solo
-- los archivos nuevos (vea LEEME.md, sección "Actualizar una base en uso").
-- =====================================================================

-- >>>>>>>>>>>>>>>>>>>> 001_esquema.sql
-- =====================================================================
-- Sistema de Órdenes de Trabajo y Actas · Flota Distrilógico
-- 001 · Esquema (Fase 1)
-- PostgreSQL estándar (versión 15 o superior). No depende de Supabase.
-- Convenciones:
--   * Todas las tablas tienen id uuid, creado_en, creado_por,
--     actualizado_en, actualizado_por.
--   * Los documentos y movimientos tienen anulado / anulado_motivo /
--     anulado_por / anulado_en. Nada se borra.
--   * Fechas: timestamptz (se muestran en America/Guayaquil).
--   * Km y horas: numeric(10,1). Códigos y placas: text.
-- =====================================================================

create extension if not exists pgcrypto;  -- gen_random_uuid() en versiones antiguas

-- Usuario que está operando. En Supabase lo pone la API; en otro servidor
-- basta con ejecutar: set request.jwt.claim.sub = '<uuid del usuario>';
create or replace function usuario_actual() returns uuid
language sql stable as $$
  select nullif(coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::json ->> 'sub')
  ), '')::uuid
$$;

-- ------------------------------------------------------------------ Seguridad
create table usuarios (
  id               uuid primary key,
  nombre_completo  text not null,
  correo           text not null unique,
  rol              text not null default 'consulta'
                   check (rol in ('administrador','jefe_taller','tecnico','gerencia','consulta')),
  telefono         text,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid,
  actualizado_en   timestamptz,
  actualizado_por  uuid
);

create table configuracion (
  id               uuid primary key default gen_random_uuid(),
  clave            text not null unique,
  valor            text not null,
  tipo_dato        text not null default 'texto' check (tipo_dato in ('numero','texto','si_no')),
  descripcion      text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table contadores_documento (
  id               uuid primary key default gen_random_uuid(),
  tipo_documento   text not null check (tipo_documento in ('AR','AE','OT','SC')),
  anio             integer not null,
  ultimo_numero    integer not null default 0,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (tipo_documento, anio)
);

create table bitacora_auditoria (
  id               uuid primary key default gen_random_uuid(),
  tabla            text not null,
  registro_id      uuid,
  accion           text not null,
  datos_antes      jsonb,
  datos_despues    jsonb,
  usuario_id       uuid,
  fecha_hora       timestamptz not null default now(),
  creado_en        timestamptz not null default now(),
  creado_por       uuid,
  actualizado_en   timestamptz,
  actualizado_por  uuid
);
create index on bitacora_auditoria (tabla, registro_id);

create table respaldos (
  id               uuid primary key default gen_random_uuid(),
  tipo             text not null check (tipo in ('semanal','manual')),
  fecha_hora       timestamptz not null default now(),
  destino          text not null,
  nombre_archivo   text,
  bytes            bigint,
  estado           text not null check (estado in ('ok','error')),
  detalle          text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid,
  actualizado_en   timestamptz,
  actualizado_por  uuid
);

-- ------------------------------------------------------------------ Catálogos
create table areas_taller (
  id                   uuid primary key default gen_random_uuid(),
  nombre               text not null unique,
  es_externo           boolean not null default false,
  requiere_cotizacion  boolean not null default false,
  orden                integer not null default 0,
  activo               boolean not null default true,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id)
);

create table tecnicos (
  id               uuid primary key default gen_random_uuid(),
  usuario_id       uuid references usuarios(id),
  nombres          text not null,
  cedula           text unique,
  telefono         text,
  area_taller_id   uuid references areas_taller(id),
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table tipos_vehiculo (
  id               uuid primary key default gen_random_uuid(),
  prefijo_codigo   text not null unique,
  nombre           text not null,
  unidad_medida    text not null default 'km' check (unidad_medida in ('km','horas')),
  diagrama         text not null check (diagrama in ('cabezal','plataforma','recolector','montacargas')),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table configuraciones_ejes (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  numero_ejes      integer not null,
  numero_llantas   integer not null,
  descripcion      text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table conductores (
  id               uuid primary key default gen_random_uuid(),
  cedula           text not null unique,
  nombres          text not null,
  apellidos        text not null,
  telefono         text,
  correo           text,
  tipo_licencia    text,
  licencia_vence   date,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table vehiculos (
  id                     uuid primary key default gen_random_uuid(),
  codigo                 text not null unique,
  placa                  text unique,
  tipo_vehiculo_id       uuid not null references tipos_vehiculo(id),
  configuracion_ejes_id  uuid references configuraciones_ejes(id),
  marca                  text,
  modelo                 text,
  anio                   integer,
  numero_chasis          text,
  numero_motor           text,
  color                  text,
  conductor_asignado_id  uuid references conductores(id),
  lectura_actual         numeric(10,1) not null default 0,
  lectura_actual_fecha   timestamptz,
  estado                 text not null default 'activo' check (estado in ('activo','inactivo','baja')),
  observaciones          text,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);

create table categorias_gasto (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  grupo            text not null check (grupo in ('Mantenimiento','Insumos','Llantas','Otros')),
  orden            integer not null default 0,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table sistemas (
  id                       uuid primary key default gen_random_uuid(),
  nombre                   text not null unique,
  categoria_preventivo_id  uuid references categorias_gasto(id),
  categoria_correctivo_id  uuid references categorias_gasto(id),
  orden                    integer not null default 0,
  activo                   boolean not null default true,
  creado_en                timestamptz not null default now(),
  creado_por               uuid references usuarios(id),
  actualizado_en           timestamptz,
  actualizado_por          uuid references usuarios(id)
);

create table items_checklist (
  id                uuid primary key default gen_random_uuid(),
  nombre            text not null,
  grupo             text not null check (grupo in ('Seguridad','Documentos','Exterior','Carga')),
  tipo_vehiculo_id  uuid references tipos_vehiculo(id),
  orden             integer not null default 0,
  activo            boolean not null default true,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id)
);

create table repuestos (
  id                  uuid primary key default gen_random_uuid(),
  codigo              text not null unique,
  descripcion         text not null,
  unidad              text not null default 'UND',
  categoria_gasto_id  uuid references categorias_gasto(id),
  activo              boolean not null default true,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id)
);

-- ------------------------------------------------------------------ Archivos
create table archivos (
  id                  uuid primary key default gen_random_uuid(),
  tipo                text not null check (tipo in ('firma','proforma')),
  categoria           text not null,
  ruta                text not null unique,
  tipo_mime           text not null,
  bytes               integer,
  tabla_origen        text not null,
  registro_origen_id  uuid not null,
  firmado_en          timestamptz not null default now(),
  usuario_id          uuid references usuarios(id),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index on archivos (tabla_origen, registro_origen_id);

-- ------------------------------------------------------------------ Actas de asignación
-- Acta de entrega: la empresa entrega el vehículo a un conductor.
-- Acta de recepción: la empresa recibe el vehículo del conductor.
-- Son documentos independientes entre sí y de las órdenes de trabajo.
create table actas_recepcion (
  id                  uuid primary key default gen_random_uuid(),
  numero              text not null unique,
  id_local            uuid unique,
  vehiculo_id         uuid not null references vehiculos(id),
  conductor_id        uuid not null references conductores(id),
  recibido_por        uuid not null references usuarios(id),
  fecha_hora          timestamptz not null default now(),
  lectura             numeric(10,1) not null check (lectura >= 0),
  lectura_hunter      numeric(10,1),
  combustible         text not null check (combustible in ('E','1/4','1/2','3/4','F')),
  motivo              text not null check (motivo in ('cambio_conductor','vacaciones_permiso','fin_relacion','ingreso_taller','siniestro','otro')),
  observaciones       text,
  firma_conductor_id  uuid references archivos(id),
  firma_recibe_id     uuid references archivos(id),
  estado              text not null default 'borrador' check (estado in ('borrador','firmada')),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index on actas_recepcion (vehiculo_id, fecha_hora);

create table checklist_recepcion (
  id                 uuid primary key default gen_random_uuid(),
  acta_recepcion_id  uuid not null references actas_recepcion(id),
  item_checklist_id  uuid not null references items_checklist(id),
  resultado          text not null check (resultado in ('ok','falta','danado')),
  observacion        text,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (acta_recepcion_id, item_checklist_id)
);

-- ------------------------------------------------------------------ Orden de trabajo
create table ordenes_trabajo (
  id                     uuid primary key default gen_random_uuid(),
  numero                 text not null unique,
  id_local               uuid unique,
  vehiculo_id            uuid not null references vehiculos(id),
  conductor_id           uuid references conductores(id),
  lectura                numeric(10,1) not null check (lectura >= 0),
  motivo_ingreso         text not null check (motivo_ingreso in ('preventivo','correctivo','llantas','siniestro','inspeccion')),
  falla_reportada        text,
  prioridad              text not null default 'media' check (prioridad in ('alta','media','baja')),
  inmovilizado           boolean not null default false,
  estado                 text not null default 'recepcion'
                         check (estado in ('recepcion','diagnostico','cotizando','esperando_repuestos',
                                           'en_reparacion','control_calidad','listo_entrega','entregado')),
  diagnostico            text,
  jefe_taller_id         uuid references usuarios(id),
  fecha_apertura         timestamptz not null default now(),
  fecha_cierre           timestamptz,
  horas_parado           numeric(10,1),
  total_horas_internas   numeric(10,1),
  anulado                boolean not null default false,
  anulado_motivo         text,
  anulado_por            uuid references usuarios(id),
  anulado_en             timestamptz,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index on ordenes_trabajo (estado);
create index on ordenes_trabajo (vehiculo_id);

create table historial_estados_ot (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  estado_anterior   text,
  estado_nuevo      text not null,
  fecha_hora        timestamptz not null default now(),
  usuario_id        uuid references usuarios(id) default usuario_actual(),
  comentario        text,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id)
);
create index on historial_estados_ot (orden_trabajo_id, fecha_hora);

create table lineas_trabajo (
  id                  uuid primary key default gen_random_uuid(),
  orden_trabajo_id    uuid not null references ordenes_trabajo(id),
  numero_linea        integer not null,
  sistema_id          uuid not null references sistemas(id),
  tipo_mantenimiento  text not null check (tipo_mantenimiento in ('preventivo','correctivo')),
  area_taller_id      uuid not null references areas_taller(id),
  ejecutor            text not null default 'interno' check (ejecutor in ('interno','tercero')),
  descripcion         text not null,
  tecnico_id          uuid references tecnicos(id),
  horas_estimadas     numeric(10,1),
  estado              text not null default 'pendiente'
                      check (estado in ('pendiente','en_proceso','esperando_repuestos','en_tercero','terminada')),
  categoria_gasto_id  uuid references categorias_gasto(id),
  categoria_manual    boolean not null default false,
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table registros_horas (
  id                uuid primary key default gen_random_uuid(),
  linea_trabajo_id  uuid not null references lineas_trabajo(id),
  tecnico_id        uuid not null references tecnicos(id),
  fecha             date not null default current_date,
  horas             numeric(10,1) not null check (horas > 0 and horas <= 24),
  nota              text,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table repuestos_linea (
  id                  uuid primary key default gen_random_uuid(),
  linea_trabajo_id    uuid not null references lineas_trabajo(id),
  repuesto_id         uuid references repuestos(id),
  codigo              text,
  descripcion         text not null,
  cantidad            numeric(10,2) not null check (cantidad > 0),
  unidad              text not null default 'UND',
  origen              text not null check (origen in ('bodega_s3','orden_compra','tercero')),
  numero_documento    text,
  categoria_gasto_id  uuid references categorias_gasto(id),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table comentarios_ot (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  usuario_id        uuid references usuarios(id) default usuario_actual(),
  fecha_hora        timestamptz not null default now(),
  texto             text not null,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table actas_entrega (
  id                  uuid primary key default gen_random_uuid(),
  numero              text not null unique,
  id_local            uuid unique,
  vehiculo_id         uuid not null references vehiculos(id),
  fecha_hora          timestamptz not null default now(),
  lectura             numeric(10,1) not null,
  combustible         text not null check (combustible in ('E','1/4','1/2','3/4','F')),
  conductor_id        uuid not null references conductores(id),
  entregado_por       uuid not null references usuarios(id),
  motivo              text not null check (motivo in ('asignacion','cambio_conductor','reemplazo_temporal','salida_taller','otro')),
  observaciones       text,
  firma_conductor_id  uuid references archivos(id),
  firma_entrega_id    uuid references archivos(id),
  estado              text not null default 'borrador' check (estado in ('borrador','firmada')),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table checklist_entrega (
  id                 uuid primary key default gen_random_uuid(),
  acta_entrega_id    uuid not null references actas_entrega(id),
  item_checklist_id  uuid not null references items_checklist(id),
  resultado          text not null check (resultado in ('ok','falta','danado')),
  observacion        text,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (acta_entrega_id, item_checklist_id)
);

create table danos_vehiculo (
  id                 uuid primary key default gen_random_uuid(),
  vehiculo_id        uuid not null references vehiculos(id),
  acta_recepcion_id  uuid references actas_recepcion(id),
  acta_entrega_id    uuid references actas_entrega(id),
  numero_marca       integer not null,
  vista              text not null check (vista in ('frontal','posterior','izquierda','derecha')),
  posicion_x         numeric(5,4) not null check (posicion_x between 0 and 1),
  posicion_y         numeric(5,4) not null check (posicion_y between 0 and 1),
  tipo_dano          text not null check (tipo_dano in ('golpe','rayon','rotura','oxidacion','otro')),
  descripcion        text,
  situacion          text not null default 'registrado' check (situacion in ('registrado','reparado')),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (acta_recepcion_id is not null or acta_entrega_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index on danos_vehiculo (vehiculo_id);

-- >>>>>>>>>>>>>>>>>>>> 002_comentarios.sql
-- =====================================================================
-- 002 · Descripción de tablas y campos (alimenta el diccionario de datos)
-- =====================================================================

comment on table usuarios is 'Personas que ingresan al sistema (unas 15).';
comment on column usuarios.id is 'El mismo identificador que tiene en el sistema de inicio de sesión.';
comment on column usuarios.nombre_completo is 'Nombre y apellido.';
comment on column usuarios.correo is 'Correo con el que ingresa.';
comment on column usuarios.rol is 'administrador | jefe_taller | tecnico | gerencia | consulta.';
comment on column usuarios.telefono is 'Celular.';
comment on column usuarios.activo is 'Si está en no, no puede ingresar. Nunca se borra.';
comment on column usuarios.creado_en is 'Fecha y hora de creación.';
comment on column usuarios.creado_por is 'Usuario que creó el registro.';
comment on column usuarios.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column usuarios.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table configuracion is 'Parámetros ajustables sin tocar el programa.';
comment on column configuracion.id is 'Identificador único universal (UUID).';
comment on column configuracion.clave is 'Nombre del parámetro: limite_aprobacion_jefe, tolerancia_factura_pct, iva_pct, umbral_labrado_mm, dias_max_llanta, diferencia_max_hunter_km.';
comment on column configuracion.valor is 'Valor actual, por ejemplo 300, 10, 15, 4, 365, 500.';
comment on column configuracion.tipo_dato is 'numero | texto | si_no. Sirve para validar al editar.';
comment on column configuracion.descripcion is 'Explicación para el administrador.';
comment on column configuracion.creado_en is 'Fecha y hora de creación.';
comment on column configuracion.creado_por is 'Usuario que creó el registro.';
comment on column configuracion.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column configuracion.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table contadores_documento is 'Lleva la numeración correlativa por tipo y año.';
comment on column contadores_documento.id is 'Identificador único universal (UUID).';
comment on column contadores_documento.tipo_documento is 'AR, AE, OT o SC.';
comment on column contadores_documento.anio is 'Año del contador (2026).';
comment on column contadores_documento.ultimo_numero is 'Último número usado. El siguiente sale de sumar 1 de forma segura, sin saltos ni repetidos.';
comment on column contadores_documento.creado_en is 'Fecha y hora de creación.';
comment on column contadores_documento.creado_por is 'Usuario que creó el registro.';
comment on column contadores_documento.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column contadores_documento.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table bitacora_auditoria is 'Registro inalterable de quién hizo qué y cuándo.';
comment on column bitacora_auditoria.id is 'Identificador único universal (UUID).';
comment on column bitacora_auditoria.tabla is 'Tabla afectada.';
comment on column bitacora_auditoria.registro_id is 'Registro afectado.';
comment on column bitacora_auditoria.accion is 'crear | modificar | anular | cambio_estado | aprobar | exportar.';
comment on column bitacora_auditoria.datos_antes is 'Valores antes del cambio.';
comment on column bitacora_auditoria.datos_despues is 'Valores después del cambio.';
comment on column bitacora_auditoria.usuario_id is 'Quién lo hizo.';
comment on column bitacora_auditoria.fecha_hora is 'Cuándo.';
comment on column bitacora_auditoria.creado_en is 'Fecha y hora de creación.';
comment on column bitacora_auditoria.creado_por is 'Usuario que creó el registro.';
comment on column bitacora_auditoria.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column bitacora_auditoria.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table respaldos is 'Historial de respaldos semanales y manuales.';
comment on column respaldos.id is 'Identificador único universal (UUID).';
comment on column respaldos.tipo is 'semanal | manual.';
comment on column respaldos.fecha_hora is 'Inicio del respaldo.';
comment on column respaldos.destino is 'google_drive | descarga.';
comment on column respaldos.nombre_archivo is 'Ej.: respaldo_2026-10-19.sql.gz';
comment on column respaldos.bytes is 'Tamaño.';
comment on column respaldos.estado is 'ok | error.';
comment on column respaldos.detalle is 'Mensaje de error si lo hubo.';
comment on column respaldos.creado_en is 'Fecha y hora de creación.';
comment on column respaldos.creado_por is 'Usuario que creó el registro.';
comment on column respaldos.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column respaldos.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table areas_taller is 'Áreas que ejecutan trabajos.';
comment on column areas_taller.id is 'Identificador único universal (UUID).';
comment on column areas_taller.nombre is 'Mecánico, Soldadura (internas); Lavadora, Talleres externos (externas).';
comment on column areas_taller.es_externo is 'Sí = el trabajo lo hace un proveedor.';
comment on column areas_taller.requiere_cotizacion is 'Sí = se pide cotización antes de enviar (Talleres externos). No en Lavadora.';
comment on column areas_taller.orden is 'Orden en listas.';
comment on column areas_taller.activo is 'Visible en listas.';
comment on column areas_taller.creado_en is 'Fecha y hora de creación.';
comment on column areas_taller.creado_por is 'Usuario que creó el registro.';
comment on column areas_taller.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column areas_taller.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table tecnicos is 'Personal que ejecuta trabajos, con o sin usuario propio.';
comment on column tecnicos.id is 'Identificador único universal (UUID).';
comment on column tecnicos.usuario_id is 'Si el técnico ingresa al sistema.';
comment on column tecnicos.nombres is 'Nombre completo.';
comment on column tecnicos.cedula is 'Cédula.';
comment on column tecnicos.telefono is 'Celular.';
comment on column tecnicos.area_taller_id is 'Área principal.';
comment on column tecnicos.activo is 'Disponible para asignar.';
comment on column tecnicos.creado_en is 'Fecha y hora de creación.';
comment on column tecnicos.creado_por is 'Usuario que creó el registro.';
comment on column tecnicos.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column tecnicos.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table tipos_vehiculo is 'Cabezal, plataforma, recolector, montacargas.';
comment on column tipos_vehiculo.id is 'Identificador único universal (UUID).';
comment on column tipos_vehiculo.prefijo_codigo is 'DC, DP, DR, MC.';
comment on column tipos_vehiculo.nombre is 'Cabezal, Plataforma, Recolector, Montacargas.';
comment on column tipos_vehiculo.unidad_medida is 'km | horas.';
comment on column tipos_vehiculo.diagrama is 'Nombre del dibujo usado para marcar daños.';
comment on column tipos_vehiculo.creado_en is 'Fecha y hora de creación.';
comment on column tipos_vehiculo.creado_por is 'Usuario que creó el registro.';
comment on column tipos_vehiculo.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column tipos_vehiculo.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table configuraciones_ejes is 'Distribución de ejes y llantas.';
comment on column configuraciones_ejes.id is 'Identificador único universal (UUID).';
comment on column configuraciones_ejes.nombre is 'Ej.: Cabezal 6x4, Plataforma 4x2, Recolector 6x4.';
comment on column configuraciones_ejes.numero_ejes is 'Cantidad de ejes.';
comment on column configuraciones_ejes.numero_llantas is 'Llantas montadas, sin contar el repuesto.';
comment on column configuraciones_ejes.descripcion is 'Notas.';
comment on column configuraciones_ejes.creado_en is 'Fecha y hora de creación.';
comment on column configuraciones_ejes.creado_por is 'Usuario que creó el registro.';
comment on column configuraciones_ejes.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column configuraciones_ejes.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table conductores is 'Conductores que entregan y reciben vehículos (sin usuario).';
comment on column conductores.id is 'Identificador único universal (UUID).';
comment on column conductores.cedula is 'Cédula.';
comment on column conductores.nombres is 'Nombres.';
comment on column conductores.apellidos is 'Apellidos.';
comment on column conductores.telefono is 'Celular para enviar el acta por WhatsApp.';
comment on column conductores.correo is 'Opcional.';
comment on column conductores.tipo_licencia is 'C, D, E…';
comment on column conductores.licencia_vence is 'Vencimiento de la licencia.';
comment on column conductores.activo is 'Disponible.';
comment on column conductores.creado_en is 'Fecha y hora de creación.';
comment on column conductores.creado_por is 'Usuario que creó el registro.';
comment on column conductores.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column conductores.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table vehiculos is 'La flota.';
comment on column vehiculos.id is 'Identificador único universal (UUID).';
comment on column vehiculos.codigo is 'Código interno: DC001, DP176.';
comment on column vehiculos.placa is 'Placa: GSA-4512. Vacía en montacargas.';
comment on column vehiculos.tipo_vehiculo_id is 'Tipo.';
comment on column vehiculos.configuracion_ejes_id is 'Configuración de ejes.';
comment on column vehiculos.marca is 'Hino, Volvo, Kenworth…';
comment on column vehiculos.modelo is 'Modelo.';
comment on column vehiculos.anio is 'Año de fabricación.';
comment on column vehiculos.numero_chasis is 'VIN o chasis.';
comment on column vehiculos.numero_motor is 'N.º de motor.';
comment on column vehiculos.color is 'Color.';
comment on column vehiculos.conductor_asignado_id is 'Conductor habitual.';
comment on column vehiculos.lectura_actual is 'Último km u horómetro confirmado.';
comment on column vehiculos.lectura_actual_fecha is 'Fecha de esa lectura.';
comment on column vehiculos.estado is 'activo | inactivo | baja.';
comment on column vehiculos.observaciones is 'Notas.';
comment on column vehiculos.creado_en is 'Fecha y hora de creación.';
comment on column vehiculos.creado_por is 'Usuario que creó el registro.';
comment on column vehiculos.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column vehiculos.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table categorias_gasto is 'Clasificación de cada trabajo (sin montos), para contar trabajos por categoría.';
comment on column categorias_gasto.id is 'Identificador único universal (UUID).';
comment on column categorias_gasto.nombre is 'Mantenimiento Preventivo, Mantenimiento Correctivo, Insumos, Llantas, Otros.';
comment on column categorias_gasto.grupo is 'Mantenimiento | Insumos | Llantas | Otros.';
comment on column categorias_gasto.orden is 'Orden en reportes.';
comment on column categorias_gasto.creado_en is 'Fecha y hora de creación.';
comment on column categorias_gasto.creado_por is 'Usuario que creó el registro.';
comment on column categorias_gasto.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column categorias_gasto.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table sistemas is 'Sistemas del vehículo.';
comment on column sistemas.id is 'Identificador único universal (UUID).';
comment on column sistemas.nombre is 'Motor, Caja, Corona, Embrague, Frenos, Suspensión, Dirección, Eléctrico, Llantas, Carrocería, Plataforma, Lavado, Otros.';
comment on column sistemas.categoria_preventivo_id is 'Categoría automática cuando el trabajo es preventivo.';
comment on column sistemas.categoria_correctivo_id is 'Categoría automática cuando es correctivo.';
comment on column sistemas.orden is 'Orden en listas.';
comment on column sistemas.activo is 'Visible.';
comment on column sistemas.creado_en is 'Fecha y hora de creación.';
comment on column sistemas.creado_por is 'Usuario que creó el registro.';
comment on column sistemas.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column sistemas.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table items_checklist is 'Elementos y documentos del checklist de ingreso y salida.';
comment on column items_checklist.id is 'Identificador único universal (UUID).';
comment on column items_checklist.nombre is 'Extintor vigente, Triángulos, Matrícula, SOAT…';
comment on column items_checklist.grupo is 'Seguridad | Documentos | Exterior | Carga.';
comment on column items_checklist.tipo_vehiculo_id is 'Vacío = aplica a todos.';
comment on column items_checklist.orden is 'Orden en pantalla.';
comment on column items_checklist.activo is 'Visible.';
comment on column items_checklist.creado_en is 'Fecha y hora de creación.';
comment on column items_checklist.creado_por is 'Usuario que creó el registro.';
comment on column items_checklist.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column items_checklist.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table repuestos is 'Catálogo de repuestos importado desde Excel del otro sistema.';
comment on column repuestos.id is 'Identificador único universal (UUID).';
comment on column repuestos.codigo is 'Código del sistema de origen.';
comment on column repuestos.descripcion is 'Descripción.';
comment on column repuestos.unidad is 'UND, GL, LT, M…';
comment on column repuestos.categoria_gasto_id is 'Categoría sugerida (ej. Insumos).';
comment on column repuestos.activo is 'Disponible para seleccionar.';
comment on column repuestos.creado_en is 'Fecha y hora de creación.';
comment on column repuestos.creado_por is 'Usuario que creó el registro.';
comment on column repuestos.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column repuestos.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table archivos is 'Índice de firmas y proformas. La base solo guarda la ruta, nunca el archivo.';
comment on column archivos.id is 'Identificador único universal (UUID).';
comment on column archivos.tipo is 'firma | proforma.';
comment on column archivos.categoria is 'firma_conductor | firma_recibe | firma_entrega | proforma.';
comment on column archivos.ruta is 'Ruta estándar: 2026/10/GSA-4512/AR-2026-00142/firma_conductor.png';
comment on column archivos.tipo_mime is 'image/png, image/webp, application/pdf.';
comment on column archivos.bytes is 'Tamaño.';
comment on column archivos.tabla_origen is 'Tabla dueña del archivo.';
comment on column archivos.registro_origen_id is 'Registro dueño del archivo.';
comment on column archivos.firmado_en is 'Fecha y hora de la firma o de la carga.';
comment on column archivos.usuario_id is 'Usuario que registró.';
comment on column archivos.anulado is 'Sí = registro anulado (no se borra).';
comment on column archivos.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column archivos.anulado_por is 'Usuario que anuló.';
comment on column archivos.anulado_en is 'Fecha y hora de la anulación.';
comment on column archivos.creado_en is 'Fecha y hora de creación.';
comment on column archivos.creado_por is 'Usuario que creó el registro.';
comment on column archivos.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column archivos.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table actas_recepcion is 'Acta de recepción: la empresa recibe el vehículo de un conductor (cambio de conductor, vacaciones, fin de relación, ingreso a taller…). Documento independiente.';
comment on column actas_recepcion.id is 'Identificador único universal (UUID).';
comment on column actas_recepcion.numero is 'AR-2026-00001.';
comment on column actas_recepcion.id_local is 'Identificador generado en la tablet; evita duplicados al sincronizar sin conexión.';
comment on column actas_recepcion.vehiculo_id is 'Vehículo.';
comment on column actas_recepcion.conductor_id is 'Conductor que devuelve (entrega) el vehículo a la empresa.';
comment on column actas_recepcion.recibido_por is 'Responsable de la empresa que recibe el vehículo.';
comment on column actas_recepcion.fecha_hora is 'Automática al iniciar.';
comment on column actas_recepcion.lectura is 'Km u horómetro al recibir.';
comment on column actas_recepcion.lectura_hunter is 'Km estimado por Hunter en ese momento (referencia).';
comment on column actas_recepcion.combustible is 'E | 1/4 | 1/2 | 3/4 | F.';
comment on column actas_recepcion.motivo is 'cambio_conductor | vacaciones_permiso | fin_relacion | ingreso_taller | siniestro | otro.';
comment on column actas_recepcion.observaciones is 'Novedades que reporta el conductor y observaciones de quien recibe.';
comment on column actas_recepcion.firma_conductor_id is 'PNG de la firma.';
comment on column actas_recepcion.firma_recibe_id is 'PNG de la firma.';
comment on column actas_recepcion.estado is 'borrador | firmada. La anulación va en la columna anulado.';
comment on column actas_recepcion.anulado is 'Sí = registro anulado (no se borra).';
comment on column actas_recepcion.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column actas_recepcion.anulado_por is 'Usuario que anuló.';
comment on column actas_recepcion.anulado_en is 'Fecha y hora de la anulación.';
comment on column actas_recepcion.creado_en is 'Fecha y hora de creación.';
comment on column actas_recepcion.creado_por is 'Usuario que creó el registro.';
comment on column actas_recepcion.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column actas_recepcion.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table checklist_recepcion is 'Resultado de cada ítem del checklist en el acta de recepción.';
comment on column checklist_recepcion.id is 'Identificador único universal (UUID).';
comment on column checklist_recepcion.acta_recepcion_id is 'Acta.';
comment on column checklist_recepcion.item_checklist_id is 'Ítem.';
comment on column checklist_recepcion.resultado is 'ok | falta | danado.';
comment on column checklist_recepcion.observacion is 'Obligatoria si no es ok.';
comment on column checklist_recepcion.creado_en is 'Fecha y hora de creación.';
comment on column checklist_recepcion.creado_por is 'Usuario que creó el registro.';
comment on column checklist_recepcion.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column checklist_recepcion.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table ordenes_trabajo is 'Orden de trabajo del taller. Se abre directamente al ingresar el vehículo; no depende de las actas.';
comment on column ordenes_trabajo.id is 'Identificador único universal (UUID).';
comment on column ordenes_trabajo.numero is 'OT-2026-00001.';
comment on column ordenes_trabajo.id_local is 'Identificador generado en la tablet; evita duplicados al sincronizar sin conexión.';
comment on column ordenes_trabajo.vehiculo_id is 'Heredado del acta.';
comment on column ordenes_trabajo.conductor_id is 'Conductor que trae el vehículo al taller (opcional).';
comment on column ordenes_trabajo.lectura is 'Km u horómetro al ingresar al taller.';
comment on column ordenes_trabajo.motivo_ingreso is 'preventivo | correctivo | llantas | siniestro | inspeccion.';
comment on column ordenes_trabajo.falla_reportada is 'Falla que reporta el conductor al ingresar.';
comment on column ordenes_trabajo.prioridad is 'alta | media | baja.';
comment on column ordenes_trabajo.inmovilizado is 'El vehículo no puede operar.';
comment on column ordenes_trabajo.estado is 'recepcion | diagnostico | cotizando | esperando_repuestos | en_reparacion | control_calidad | listo_entrega | entregado.';
comment on column ordenes_trabajo.diagnostico is 'Diagnóstico del jefe de taller.';
comment on column ordenes_trabajo.jefe_taller_id is 'Responsable.';
comment on column ordenes_trabajo.fecha_apertura is 'Ingreso del vehículo al taller (inicio del tiempo parado).';
comment on column ordenes_trabajo.fecha_cierre is 'Fecha y hora de cierre (vehículo entregado por el taller).';
comment on column ordenes_trabajo.horas_parado is 'Apertura → cierre, en horas. Se calcula al cerrar.';
comment on column ordenes_trabajo.total_horas_internas is 'Suma de horas de técnicos. Se calcula al cerrar.';
comment on column ordenes_trabajo.anulado is 'Sí = registro anulado (no se borra).';
comment on column ordenes_trabajo.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column ordenes_trabajo.anulado_por is 'Usuario que anuló.';
comment on column ordenes_trabajo.anulado_en is 'Fecha y hora de la anulación.';
comment on column ordenes_trabajo.creado_en is 'Fecha y hora de creación.';
comment on column ordenes_trabajo.creado_por is 'Usuario que creó el registro.';
comment on column ordenes_trabajo.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column ordenes_trabajo.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table historial_estados_ot is 'Cada cambio de estado de la OT. Sirve para medir el tiempo en cada estado.';
comment on column historial_estados_ot.id is 'Identificador único universal (UUID).';
comment on column historial_estados_ot.orden_trabajo_id is 'OT.';
comment on column historial_estados_ot.estado_anterior is 'Estado de donde sale.';
comment on column historial_estados_ot.estado_nuevo is 'Estado al que entra.';
comment on column historial_estados_ot.fecha_hora is 'Cuándo.';
comment on column historial_estados_ot.usuario_id is 'Quién.';
comment on column historial_estados_ot.comentario is 'Opcional.';
comment on column historial_estados_ot.creado_en is 'Fecha y hora de creación.';
comment on column historial_estados_ot.creado_por is 'Usuario que creó el registro.';
comment on column historial_estados_ot.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column historial_estados_ot.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table lineas_trabajo is 'Cada trabajo dentro de una OT.';
comment on column lineas_trabajo.id is 'Identificador único universal (UUID).';
comment on column lineas_trabajo.orden_trabajo_id is 'OT.';
comment on column lineas_trabajo.numero_linea is '1, 2, 3…';
comment on column lineas_trabajo.sistema_id is 'Sistema intervenido.';
comment on column lineas_trabajo.tipo_mantenimiento is 'preventivo | correctivo.';
comment on column lineas_trabajo.area_taller_id is 'Mecánico, Soldadura, Lavadora o Externos.';
comment on column lineas_trabajo.ejecutor is 'interno | tercero.';
comment on column lineas_trabajo.descripcion is 'Qué se hace.';
comment on column lineas_trabajo.tecnico_id is 'Responsable.';
comment on column lineas_trabajo.horas_estimadas is 'Estimado.';
comment on column lineas_trabajo.estado is 'pendiente | en_proceso | esperando_repuestos | en_tercero | terminada.';
comment on column lineas_trabajo.categoria_gasto_id is 'Automática según sistema y tipo.';
comment on column lineas_trabajo.categoria_manual is 'Sí = alguien la cambió a mano.';
comment on column lineas_trabajo.anulado is 'Sí = registro anulado (no se borra).';
comment on column lineas_trabajo.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column lineas_trabajo.anulado_por is 'Usuario que anuló.';
comment on column lineas_trabajo.anulado_en is 'Fecha y hora de la anulación.';
comment on column lineas_trabajo.creado_en is 'Fecha y hora de creación.';
comment on column lineas_trabajo.creado_por is 'Usuario que creó el registro.';
comment on column lineas_trabajo.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column lineas_trabajo.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table registros_horas is 'Horas trabajadas por técnico. Base de la productividad.';
comment on column registros_horas.id is 'Identificador único universal (UUID).';
comment on column registros_horas.linea_trabajo_id is 'Línea.';
comment on column registros_horas.tecnico_id is 'Técnico.';
comment on column registros_horas.fecha is 'Día trabajado.';
comment on column registros_horas.horas is 'Horas.';
comment on column registros_horas.nota is 'Avance.';
comment on column registros_horas.anulado is 'Sí = registro anulado (no se borra).';
comment on column registros_horas.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column registros_horas.anulado_por is 'Usuario que anuló.';
comment on column registros_horas.anulado_en is 'Fecha y hora de la anulación.';
comment on column registros_horas.creado_en is 'Fecha y hora de creación.';
comment on column registros_horas.creado_por is 'Usuario que creó el registro.';
comment on column registros_horas.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column registros_horas.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table repuestos_linea is 'Repuestos e insumos usados. Sin montos.';
comment on column repuestos_linea.id is 'Identificador único universal (UUID).';
comment on column repuestos_linea.linea_trabajo_id is 'Línea.';
comment on column repuestos_linea.repuesto_id is 'Del catálogo, si existe.';
comment on column repuestos_linea.codigo is 'Código (copiado).';
comment on column repuestos_linea.descripcion is 'Descripción (copiada).';
comment on column repuestos_linea.cantidad is 'Cantidad.';
comment on column repuestos_linea.unidad is 'Unidad.';
comment on column repuestos_linea.origen is 'bodega_s3 | orden_compra | tercero.';
comment on column repuestos_linea.numero_documento is 'N.º de S3 u OC.';
comment on column repuestos_linea.categoria_gasto_id is 'Normalmente la de la línea; Insumos para aceites, filtros, etc.';
comment on column repuestos_linea.anulado is 'Sí = registro anulado (no se borra).';
comment on column repuestos_linea.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column repuestos_linea.anulado_por is 'Usuario que anuló.';
comment on column repuestos_linea.anulado_en is 'Fecha y hora de la anulación.';
comment on column repuestos_linea.creado_en is 'Fecha y hora de creación.';
comment on column repuestos_linea.creado_por is 'Usuario que creó el registro.';
comment on column repuestos_linea.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column repuestos_linea.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table comentarios_ot is 'Comentarios internos.';
comment on column comentarios_ot.id is 'Identificador único universal (UUID).';
comment on column comentarios_ot.orden_trabajo_id is 'OT.';
comment on column comentarios_ot.usuario_id is 'Autor.';
comment on column comentarios_ot.fecha_hora is 'Cuándo.';
comment on column comentarios_ot.texto is 'Comentario.';
comment on column comentarios_ot.anulado is 'Sí = registro anulado (no se borra).';
comment on column comentarios_ot.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column comentarios_ot.anulado_por is 'Usuario que anuló.';
comment on column comentarios_ot.anulado_en is 'Fecha y hora de la anulación.';
comment on column comentarios_ot.creado_en is 'Fecha y hora de creación.';
comment on column comentarios_ot.creado_por is 'Usuario que creó el registro.';
comment on column comentarios_ot.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column comentarios_ot.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table actas_entrega is 'Acta de entrega: la empresa entrega (asigna) el vehículo a un conductor. Documento independiente.';
comment on column actas_entrega.id is 'Identificador único universal (UUID).';
comment on column actas_entrega.numero is 'AE-2026-00001.';
comment on column actas_entrega.id_local is 'Identificador generado en la tablet; evita duplicados al sincronizar sin conexión.';
comment on column actas_entrega.vehiculo_id is 'Vehículo.';
comment on column actas_entrega.fecha_hora is 'Fecha y hora de la entrega.';
comment on column actas_entrega.lectura is 'Km u horómetro al entregar.';
comment on column actas_entrega.combustible is 'E | 1/4 | 1/2 | 3/4 | F.';
comment on column actas_entrega.conductor_id is 'Conductor que recibe el vehículo (queda asignado a él).';
comment on column actas_entrega.entregado_por is 'Responsable de la empresa que entrega el vehículo.';
comment on column actas_entrega.motivo is 'asignacion | cambio_conductor | reemplazo_temporal | salida_taller | otro.';
comment on column actas_entrega.observaciones is 'Observaciones de la entrega.';
comment on column actas_entrega.firma_conductor_id is 'PNG de la firma del conductor que recibe.';
comment on column actas_entrega.firma_entrega_id is 'PNG de la firma del responsable que entrega.';
comment on column actas_entrega.estado is 'borrador | firmada. La anulación va en la columna anulado.';
comment on column actas_entrega.anulado is 'Sí = registro anulado (no se borra).';
comment on column actas_entrega.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column actas_entrega.anulado_por is 'Usuario que anuló.';
comment on column actas_entrega.anulado_en is 'Fecha y hora de la anulación.';
comment on column actas_entrega.creado_en is 'Fecha y hora de creación.';
comment on column actas_entrega.creado_por is 'Usuario que creó el registro.';
comment on column actas_entrega.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column actas_entrega.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table checklist_entrega is 'Resultado de cada ítem del checklist en el acta de entrega.';
comment on column checklist_entrega.id is 'Identificador único universal (UUID).';
comment on column checklist_entrega.acta_entrega_id is 'Acta.';
comment on column checklist_entrega.item_checklist_id is 'Ítem.';
comment on column checklist_entrega.resultado is 'ok | falta | danado.';
comment on column checklist_entrega.observacion is 'Obligatoria si no es ok.';
comment on column checklist_entrega.creado_en is 'Fecha y hora de creación.';
comment on column checklist_entrega.creado_por is 'Usuario que creó el registro.';
comment on column checklist_entrega.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column checklist_entrega.actualizado_por is 'Usuario que hizo la última modificación.';

comment on table danos_vehiculo is 'Marcas del diagrama de daños registradas en un acta de entrega o de recepción.';
comment on column danos_vehiculo.id is 'Identificador único universal (UUID).';
comment on column danos_vehiculo.vehiculo_id is 'Vehículo.';
comment on column danos_vehiculo.acta_recepcion_id is 'Acta de recepción donde se registró (si aplica).';
comment on column danos_vehiculo.acta_entrega_id is 'Acta de entrega donde se registró (si aplica).';
comment on column danos_vehiculo.numero_marca is 'N.º visible en el dibujo.';
comment on column danos_vehiculo.vista is 'frontal | posterior | izquierda | derecha.';
comment on column danos_vehiculo.posicion_x is 'Horizontal de 0 a 1 (independiente del tamaño de pantalla).';
comment on column danos_vehiculo.posicion_y is 'Vertical de 0 a 1.';
comment on column danos_vehiculo.tipo_dano is 'golpe | rayon | rotura | oxidacion | otro.';
comment on column danos_vehiculo.descripcion is 'Detalle escrito del daño.';
comment on column danos_vehiculo.situacion is 'registrado | reparado.';
comment on column danos_vehiculo.anulado is 'Sí = registro anulado (no se borra).';
comment on column danos_vehiculo.anulado_motivo is 'Motivo de la anulación (obligatorio al anular).';
comment on column danos_vehiculo.anulado_por is 'Usuario que anuló.';
comment on column danos_vehiculo.anulado_en is 'Fecha y hora de la anulación.';
comment on column danos_vehiculo.creado_en is 'Fecha y hora de creación.';
comment on column danos_vehiculo.creado_por is 'Usuario que creó el registro.';
comment on column danos_vehiculo.actualizado_en is 'Fecha y hora de la última modificación.';
comment on column danos_vehiculo.actualizado_por is 'Usuario que hizo la última modificación.';


-- >>>>>>>>>>>>>>>>>>>> 003_funciones.sql
set client_min_messages = warning;
-- =====================================================================
-- 003 · Funciones, reglas y auditoría (PL/pgSQL estándar)
-- =====================================================================

-- --------------------------------------------------------------- Rol actual
create or replace function rol_actual() returns text
language sql stable security definer set search_path = public as $$
  select rol from usuarios where id = usuario_actual() and activo
$$;

-- ---------------------------------------------- Columnas comunes automáticas
create or replace function tg_columnas_comunes() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.creado_en := coalesce(new.creado_en, now());
    new.creado_por := coalesce(new.creado_por, usuario_actual());
  else
    new.creado_en := old.creado_en;
    new.creado_por := old.creado_por;
    new.actualizado_en := now();
    new.actualizado_por := usuario_actual();
  end if;
  return new;
end $$;

-- -------------------------------------------------------- Anulación con datos
create or replace function tg_anulacion() returns trigger
language plpgsql as $$
begin
  if new.anulado and not old.anulado then
    new.anulado_en := now();
    new.anulado_por := usuario_actual();
  elsif old.anulado and not new.anulado then
    raise exception 'Un registro anulado no se puede reactivar.';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------- Nadie borra nada
create or replace function tg_prohibir_borrado() returns trigger
language plpgsql as $$
begin
  raise exception 'No se permite borrar registros de %. Use "anular" con un motivo.', tg_table_name;
end $$;

-- -------------------------------------------------------- Bitácora auditoría
create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) end, to_jsonb(new), usuario_actual());
  return null;
end $$;

-- Aplica los disparadores a todas las tablas del esquema (excepto bitácora)
do $$
declare t record;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE'
             and table_name not in ('bitacora_auditoria')
  loop
    execute format('drop trigger if exists t1_columnas_comunes on %I', t.table_name);
    execute format('create trigger t1_columnas_comunes before insert or update on %I
                    for each row execute function tg_columnas_comunes()', t.table_name);
    execute format('drop trigger if exists t9_auditoria on %I', t.table_name);
    if t.table_name not in ('contadores_documento') then
      execute format('create trigger t9_auditoria after insert or update on %I
                      for each row execute function tg_auditoria()', t.table_name);
    end if;
    if exists (select 1 from information_schema.columns
               where table_schema='public' and table_name=t.table_name and column_name='anulado') then
      execute format('drop trigger if exists t2_anulacion on %I', t.table_name);
      execute format('create trigger t2_anulacion before update on %I
                      for each row execute function tg_anulacion()', t.table_name);
    end if;
  end loop;
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE'
  loop
    execute format('drop trigger if exists t0_sin_borrar on %I', t.table_name);
    execute format('create trigger t0_sin_borrar before delete on %I
                    for each row execute function tg_prohibir_borrado()', t.table_name);
  end loop;
end $$;

-- ------------------------------------------------------ Numeración correlativa
-- Devuelve por ejemplo 'OT-2026-00001'. Sin saltos ni repetidos aunque dos
-- personas guarden al mismo tiempo.
create or replace function siguiente_numero(p_tipo text) returns text
language plpgsql security definer set search_path = public as $$
declare v_anio int := extract(year from (now() at time zone 'America/Guayaquil'));
        v_num int;
begin
  insert into contadores_documento (tipo_documento, anio, ultimo_numero)
  values (p_tipo, v_anio, 1)
  on conflict (tipo_documento, anio)
  do update set ultimo_numero = contadores_documento.ultimo_numero + 1
  returning ultimo_numero into v_num;
  return p_tipo || '-' || v_anio || '-' || lpad(v_num::text, 5, '0');
end $$;
revoke all on function siguiente_numero(text) from public;

-- ------------------------------------------------- Línea de trabajo: número y categoría
create or replace function tg_linea_trabajo() returns trigger
language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    select coalesce(max(numero_linea), 0) + 1 into new.numero_linea
      from lineas_trabajo where orden_trabajo_id = new.orden_trabajo_id;
  end if;
  if exists (select 1 from areas_taller where id = new.area_taller_id and es_externo) then
    new.ejecutor := 'tercero';
  end if;
  if not new.categoria_manual then
    select case when new.tipo_mantenimiento = 'preventivo'
                then categoria_preventivo_id else categoria_correctivo_id end
      into new.categoria_gasto_id from sistemas where id = new.sistema_id;
  end if;
  if exists (select 1 from ordenes_trabajo where id = new.orden_trabajo_id and estado = 'entregado')
     and (tg_op = 'INSERT' or new.estado is distinct from old.estado) then
    raise exception 'La OT ya está cerrada; no se pueden agregar ni cambiar trabajos.';
  end if;
  return new;
end $$;
create trigger t3_linea_trabajo before insert or update on lineas_trabajo
  for each row execute function tg_linea_trabajo();

-- ============================================ Actas de asignación (independientes)
-- Las funciones de actas y de apertura de OT validan el rol y luego actúan con
-- permisos del sistema (security definer) para poder actualizar el vehículo
-- (lectura y conductor asignado) aunque las registre un técnico.
-- Cada acta se registra en 2 pasos: (1) datos + número, (2) firmas.
-- Ambos pasos son idempotentes (se pueden repetir sin duplicar).

create or replace function registrar_acta(p_tipo text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_veh vehiculos; v_id uuid; v_num text; v_estado text; v_item jsonb; v_dano jsonb;
begin
  if p_tipo not in ('recepcion','entrega') then raise exception 'Tipo de acta no válido.'; end if;
  if coalesce(rol_actual(), '') not in ('administrador','jefe_taller','tecnico') then
    raise exception 'Su usuario no puede registrar actas.';
  end if;
  if p_tipo = 'recepcion' then
    select id, numero, estado into v_id, v_num, v_estado from actas_recepcion where id_local = (p->>'id_local')::uuid;
  else
    select id, numero, estado into v_id, v_num, v_estado from actas_entrega where id_local = (p->>'id_local')::uuid;
  end if;
  if v_id is not null then
    return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'estado', v_estado);
  end if;

  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if not found then raise exception 'Vehículo no encontrado.'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).',
      p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;

  if p_tipo = 'recepcion' then
    insert into actas_recepcion (numero, id_local, vehiculo_id, conductor_id, recibido_por, fecha_hora,
           lectura, lectura_hunter, combustible, motivo, observaciones)
    values (siguiente_numero('AR'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid,
            usuario_actual(), coalesce((p->>'fecha_hora')::timestamptz, now()),
            (p->>'lectura')::numeric, (p->>'lectura_hunter')::numeric, p->>'combustible',
            p->>'motivo', p->>'observaciones')
    returning id, numero, estado into v_id, v_num, v_estado;
  else
    insert into actas_entrega (numero, id_local, vehiculo_id, conductor_id, entregado_por, fecha_hora,
           lectura, combustible, motivo, observaciones)
    values (siguiente_numero('AE'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid,
            usuario_actual(), coalesce((p->>'fecha_hora')::timestamptz, now()),
            (p->>'lectura')::numeric, p->>'combustible', p->>'motivo', p->>'observaciones')
    returning id, numero, estado into v_id, v_num, v_estado;
  end if;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if p_tipo = 'recepcion' then
      insert into checklist_recepcion (acta_recepcion_id, item_checklist_id, resultado, observacion)
      values (v_id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    else
      insert into checklist_entrega (acta_entrega_id, item_checklist_id, resultado, observacion)
      values (v_id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, acta_recepcion_id, acta_entrega_id, numero_marca, vista,
           posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, case when p_tipo = 'recepcion' then v_id end, case when p_tipo = 'entrega' then v_id end,
            (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'estado', v_estado);
end $$;

-- Paso 2: guarda las firmas (PNG ya subidos), marca el acta como firmada,
-- actualiza la lectura del vehículo y su conductor asignado.
create or replace function firmar_acta(p_tipo text, p_acta uuid, p_ruta_firma_conductor text, p_ruta_firma_responsable text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_num text; v_estado text; v_veh uuid; v_cond uuid; v_lect numeric; v_fecha timestamptz;
        v_tabla text := case when p_tipo = 'recepcion' then 'actas_recepcion' else 'actas_entrega' end;
        v_f1 uuid; v_f2 uuid;
begin
  if coalesce(rol_actual(), '') not in ('administrador','jefe_taller','tecnico') then
    raise exception 'Su usuario no puede firmar actas.';
  end if;
  if p_tipo = 'recepcion' then
    select numero, estado, vehiculo_id, conductor_id, lectura, fecha_hora into v_num, v_estado, v_veh, v_cond, v_lect, v_fecha
      from actas_recepcion where id = p_acta for update;
  elsif p_tipo = 'entrega' then
    select numero, estado, vehiculo_id, conductor_id, lectura, fecha_hora into v_num, v_estado, v_veh, v_cond, v_lect, v_fecha
      from actas_entrega where id = p_acta for update;
  else raise exception 'Tipo de acta no válido.';
  end if;
  if v_num is null then raise exception 'Acta no encontrada.'; end if;
  if v_estado = 'firmada' then return jsonb_build_object('acta_numero', v_num); end if;
  if coalesce(p_ruta_firma_conductor,'') = '' or coalesce(p_ruta_firma_responsable,'') = '' then
    raise exception 'Faltan las firmas del conductor y del responsable.';
  end if;

  insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id, usuario_id)
  values ('firma','firma_conductor', p_ruta_firma_conductor, 'image/png', v_tabla, p_acta, usuario_actual())
  on conflict (ruta) do update set ruta = excluded.ruta returning id into v_f1;
  insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id, usuario_id)
  values ('firma', case when p_tipo = 'recepcion' then 'firma_recibe' else 'firma_entrega' end,
          p_ruta_firma_responsable, 'image/png', v_tabla, p_acta, usuario_actual())
  on conflict (ruta) do update set ruta = excluded.ruta returning id into v_f2;

  if p_tipo = 'recepcion' then
    update actas_recepcion set estado = 'firmada', firma_conductor_id = v_f1, firma_recibe_id = v_f2 where id = p_acta;
    -- El conductor deja de tener asignado el vehículo
    update vehiculos set conductor_asignado_id = null where id = v_veh and conductor_asignado_id = v_cond;
  else
    update actas_entrega set estado = 'firmada', firma_conductor_id = v_f1, firma_entrega_id = v_f2 where id = p_acta;
    -- El vehículo queda asignado al conductor que lo recibe
    update vehiculos set conductor_asignado_id = v_cond where id = v_veh;
  end if;
  update vehiculos set lectura_actual = v_lect, lectura_actual_fecha = v_fecha
   where id = v_veh and lectura_actual <= v_lect;
  return jsonb_build_object('acta_numero', v_num);
end $$;

-- ============================================ Orden de trabajo
-- Se abre directamente al ingresar el vehículo al taller. Idempotente por id_local.
create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text;
begin
  if coalesce(rol_actual(), '') not in ('administrador','jefe_taller','tecnico') then
    raise exception 'Su usuario no puede abrir órdenes de trabajo.';
  end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if not found then raise exception 'Vehículo no encontrado.'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).',
      p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;
  select numero into v_abierta from ordenes_trabajo
   where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
  if v_abierta is not null then
    raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
  end if;
  insert into ordenes_trabajo (numero, id_local, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid, (p->>'lectura')::numeric,
          p->>'motivo_ingreso', p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'jefe_taller' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()))
  returning * into v_ot;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura
   where id = v_veh.id and lectura_actual <= v_ot.lectura;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

-- Cambio de estado. Pasar a "entregado" cierra la OT (todos los trabajos
-- deben estar terminados o anulados) y calcula el tiempo de vehículo parado.
create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text default null)
returns void language plpgsql set search_path = public as $$
declare v_ot ordenes_trabajo;
begin
  if coalesce(rol_actual(), '') not in ('administrador','jefe_taller') then
    raise exception 'Solo el jefe de taller puede cambiar el estado de la OT.';
  end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if p_estado in ('listo_entrega','entregado') and exists (
       select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
    raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
      case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
  end if;
  if p_estado = 'entregado' and not exists (
       select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado) then
    raise exception 'La OT no tiene trabajos registrados. Agregue al menos uno o anule la OT.';
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = (select coalesce(sum(h.horas),0) from registros_horas h
                                 join lineas_trabajo l on l.id = h.linea_trabajo_id
                                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado)
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $$;

-- ============================================ Vistas de consulta
create or replace view v_tablero_ot with (security_invoker = true) as
select o.id, o.numero, o.estado, o.prioridad, o.inmovilizado, o.fecha_apertura, o.fecha_cierre,
       o.lectura, o.motivo_ingreso, o.falla_reportada, o.diagnostico, o.anulado, o.conductor_id,
       v.id as vehiculo_id, v.codigo, v.placa, t.nombre as tipo_vehiculo, t.unidad_medida,
       round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1) as horas_parado_actual,
       (select max(h.fecha_hora) from historial_estados_ot h where h.orden_trabajo_id = o.id) as desde_estado,
       (select count(*) from lineas_trabajo l where l.orden_trabajo_id = o.id and not l.anulado) as lineas,
       (select count(*) from lineas_trabajo l where l.orden_trabajo_id = o.id and not l.anulado and l.estado = 'terminada') as lineas_terminadas
  from ordenes_trabajo o
  join vehiculos v on v.id = o.vehiculo_id
  join tipos_vehiculo t on t.id = v.tipo_vehiculo_id;

-- Todas las actas (entrega y recepción) en una sola lista
create or replace view v_actas with (security_invoker = true) as
select 'recepcion'::text as tipo, a.id, a.numero, a.fecha_hora, a.vehiculo_id, v.codigo, v.placa,
       a.conductor_id, c.nombres || ' ' || c.apellidos as conductor, c.telefono as conductor_telefono,
       a.recibido_por as responsable_id, a.lectura, a.combustible, a.motivo, a.estado, a.anulado, a.anulado_motivo
  from actas_recepcion a join vehiculos v on v.id = a.vehiculo_id join conductores c on c.id = a.conductor_id
union all
select 'entrega', e.id, e.numero, e.fecha_hora, e.vehiculo_id, v.codigo, v.placa,
       e.conductor_id, c.nombres || ' ' || c.apellidos, c.telefono,
       e.entregado_por, e.lectura, e.combustible, e.motivo, e.estado, e.anulado, e.anulado_motivo
  from actas_entrega e join vehiculos v on v.id = e.vehiculo_id join conductores c on c.id = e.conductor_id;

create or replace view v_lineas_trabajo with (security_invoker = true) as
select l.*, s.nombre as sistema, ar.nombre as area, ar.es_externo, te.nombres as tecnico,
       te.usuario_id as tecnico_usuario_id, c.nombre as categoria_gasto,
       (select coalesce(sum(h.horas),0) from registros_horas h where h.linea_trabajo_id = l.id and not h.anulado) as horas_reales
  from lineas_trabajo l
  join sistemas s on s.id = l.sistema_id
  join areas_taller ar on ar.id = l.area_taller_id
  left join tecnicos te on te.id = l.tecnico_id
  left join categorias_gasto c on c.id = l.categoria_gasto_id;

-- Diccionario de datos siempre actualizado, leído del propio catálogo de PostgreSQL.
create or replace view v_diccionario_datos with (security_invoker = true) as
select c.relname::text as tabla,
       obj_description(c.oid, 'pg_class') as descripcion_tabla,
       a.attnum::int as orden,
       a.attname::text as campo,
       replace(format_type(a.atttypid, a.atttypmod), 'timestamp with time zone', 'timestamptz') as tipo,
       a.attnotnull as obligatorio,
       col_description(c.oid, a.attnum) as significado
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  join pg_attribute a on a.attrelid = c.oid
 where n.nspname = 'public' and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
 order by 1, 3;

-- >>>>>>>>>>>>>>>>>>>> 004_seguridad.sql
set client_min_messages = warning;
-- =====================================================================
-- 004 · Permisos por rol (Row Level Security de PostgreSQL)
-- Requiere los roles "authenticated" y "anon" (Supabase ya los trae).
-- Nadie tiene permiso de borrar: los registros se anulan.
-- =====================================================================

do $$
declare t record;
  -- Catálogos que solo modifica el administrador
  solo_admin text[] := array['configuracion','areas_taller','tipos_vehiculo','configuraciones_ejes',
                             'categorias_gasto','sistemas','items_checklist'];
  -- Catálogos que modifican administrador y jefe de taller
  admin_jefe text[] := array['vehiculos','conductores','tecnicos','repuestos'];
  -- Movimientos del taller (administrador, jefe de taller y técnico)
  operativas text[] := array['actas_recepcion','checklist_recepcion','actas_entrega','checklist_entrega','danos_vehiculo','archivos',
                             'lineas_trabajo','registros_horas','repuestos_linea','comentarios_ot',
                             'historial_estados_ot'];
  -- Solo administrador y jefe de taller
  jefe text[] := array['ordenes_trabajo'];
begin
  for t in select table_name from information_schema.tables
           where table_schema='public' and table_type='BASE TABLE' loop
    execute format('alter table %I enable row level security', t.table_name);
    execute format('drop policy if exists leer on %I', t.table_name);
    execute format('drop policy if exists crear on %I', t.table_name);
    execute format('drop policy if exists modificar on %I', t.table_name);

    if t.table_name in ('bitacora_auditoria','respaldos') then
      execute format($p$create policy leer on %I for select to authenticated
                        using (rol_actual() = 'administrador')$p$, t.table_name);
      continue;
    end if;
    if t.table_name = 'contadores_documento' then
      continue;  -- solo a través de siguiente_numero()
    end if;

    execute format($p$create policy leer on %I for select to authenticated
                      using (rol_actual() is not null)$p$, t.table_name);

    if t.table_name = 'usuarios' then
      execute $p$create policy modificar on usuarios for update to authenticated
                 using (rol_actual() = 'administrador') with check (rol_actual() = 'administrador')$p$;
    elsif t.table_name = any(solo_admin) then
      execute format($p$create policy crear on %I for insert to authenticated
                        with check (rol_actual() = 'administrador')$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated
                        using (rol_actual() = 'administrador')$p$, t.table_name);
    elsif t.table_name = any(admin_jefe) or t.table_name = any(jefe) then
      execute format($p$create policy crear on %I for insert to authenticated
                        with check (rol_actual() in ('administrador','jefe_taller'))$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated
                        using (rol_actual() in ('administrador','jefe_taller'))$p$, t.table_name);
    elsif t.table_name = any(operativas) then
      execute format($p$create policy crear on %I for insert to authenticated
                        with check (rol_actual() in ('administrador','jefe_taller','tecnico'))$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated
                        using (rol_actual() in ('administrador','jefe_taller','tecnico'))$p$, t.table_name);
    end if;
  end loop;
end $$;

-- Las funciones de negocio corren con los permisos del usuario que las llama
grant execute on function registrar_acta(text,jsonb), firmar_acta(text,uuid,text,text), abrir_ot(jsonb),
      cambiar_estado_ot(uuid,text,text), rol_actual(), usuario_actual() to authenticated;
grant execute on function siguiente_numero(text) to authenticated;
grant select on v_tablero_ot, v_lineas_trabajo, v_actas to authenticated;
revoke all on v_diccionario_datos from anon, authenticated;
grant select on v_diccionario_datos to authenticated;
revoke all on all tables in schema public from anon;

-- Las funciones de negocio no se pueden llamar sin iniciar sesión
revoke execute on function registrar_acta(text,jsonb), firmar_acta(text,uuid,text,text), abrir_ot(jsonb),
       cambiar_estado_ot(uuid,text,text), siguiente_numero(text) from public, anon;

-- >>>>>>>>>>>>>>>>>>>> 005_supabase.sql
set client_min_messages = warning;
-- =====================================================================
-- 005 · Ajustes propios de Supabase (inicio de sesión y almacenamiento)
-- Es el ÚNICO archivo que depende de Supabase. Si se migra a otro
-- servidor, este archivo se reemplaza por el equivalente del nuevo
-- sistema de usuarios y de archivos (ver LEEME.md).
-- =====================================================================

-- Al crear un usuario en Supabase Auth se crea su ficha en "usuarios",
-- SIEMPRE inactiva y con rol "consulta". Solo un administrador la activa y le
-- da rol (desde la pantalla Usuarios o la función /api/usuarios). Así nadie
-- puede darse permisos a sí mismo aunque logre registrarse.
create or replace function public.tg_nuevo_usuario_auth() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.usuarios (id, nombre_completo, correo, rol, telefono, activo)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'nombre_completo', split_part(new.email, '@', 1)),
          new.email, 'consulta', new.raw_user_meta_data->>'telefono', false)
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists al_crear_usuario on auth.users;
create trigger al_crear_usuario after insert on auth.users
  for each row execute function public.tg_nuevo_usuario_auth();

-- Carpeta privada para firmas (PNG) y proformas.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('archivos', 'archivos', false, 512000, array['image/png','image/webp','image/jpeg','application/pdf'])
on conflict (id) do nothing;

drop policy if exists "archivos_leer" on storage.objects;
create policy "archivos_leer" on storage.objects for select to authenticated
  using (bucket_id = 'archivos' and public.rol_actual() is not null);

drop policy if exists "archivos_subir" on storage.objects;
create policy "archivos_subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and public.rol_actual() in ('administrador','jefe_taller','tecnico'));

-- >>>>>>>>>>>>>>>>>>>> 006_datos_iniciales.sql
-- =====================================================================
-- 006 · Catálogos iniciales (se pueden editar después desde la app)
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('nombre_empresa','DISTRILÓGICO','texto','Nombre que aparece en el encabezado de los PDF.'),
 ('ruc_empresa','0990000000001','texto','RUC que aparece en los PDF.'),
 ('direccion_empresa','Guayaquil, Ecuador','texto','Dirección para los PDF.'),
 ('telefono_empresa','','texto','Teléfono para los PDF.'),
 ('diferencia_max_hunter_km','500','numero','Aviso si el km del acta difiere más que esto del km estimado por Hunter.'),
 ('limite_aprobacion_jefe','300','numero','Cotizaciones con subtotal hasta este valor las aprueba el jefe de taller; más, gerencia.'),
 ('tolerancia_factura_pct','10','numero','Alerta si la factura supera lo cotizado en más de este porcentaje.'),
 ('iva_pct','15','numero','Porcentaje de IVA para cotizaciones de terceros.');

insert into areas_taller (nombre, es_externo, requiere_cotizacion, orden) values
 ('Mecánico', false, false, 1),
 ('Soldadura', false, false, 2),
 ('Lavadora', true, false, 3),
 ('Talleres externos', true, true, 4);

insert into tipos_vehiculo (prefijo_codigo, nombre, unidad_medida, diagrama) values
 ('DC','Cabezal','km','cabezal'),
 ('DP','Plataforma','km','plataforma'),
 ('DR','Recolector','km','recolector'),
 ('MC','Montacargas','horas','montacargas');

insert into configuraciones_ejes (nombre, numero_ejes, numero_llantas, descripcion) values
 ('Cabezal 6x4', 3, 10, '1 eje direccional + 2 ejes de tracción con llanta doble'),
 ('Cabezal 4x2', 2, 6, '1 eje direccional + 1 eje de tracción con llanta doble'),
 ('Plataforma 4x2', 2, 6, '1 eje direccional + 1 eje trasero con llanta doble'),
 ('Plataforma 6x4', 3, 10, '1 eje direccional + 2 ejes traseros con llanta doble'),
 ('Recolector 4x2', 2, 6, '1 eje direccional + 1 eje trasero con llanta doble'),
 ('Recolector 6x4', 3, 10, '1 eje direccional + 2 ejes traseros con llanta doble'),
 ('Montacargas', 2, 4, '2 ejes con llanta simple');

insert into categorias_gasto (nombre, grupo, orden) values
 ('Mantenimiento Preventivo','Mantenimiento',1),
 ('Mantenimiento Correctivo','Mantenimiento',2),
 ('Insumos','Insumos',3),
 ('Llantas','Llantas',4),
 ('Otros','Otros',5);

insert into sistemas (nombre, orden, categoria_preventivo_id, categoria_correctivo_id)
select s.nombre, s.orden,
       (select id from categorias_gasto where nombre = s.prev),
       (select id from categorias_gasto where nombre = s.corr)
from (values
 ('Motor',1,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Caja',2,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Corona',3,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Embrague',4,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Frenos',5,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Suspensión',6,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Dirección',7,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Eléctrico',8,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Llantas',9,'Llantas','Llantas'),
 ('Carrocería',10,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Plataforma',11,'Mantenimiento Preventivo','Mantenimiento Correctivo'),
 ('Lavado',12,'Otros','Otros'),
 ('Otros',13,'Otros','Otros')
) as s(nombre, orden, prev, corr);

insert into items_checklist (nombre, grupo, orden) values
 ('Extintor vigente','Seguridad',1),
 ('Triángulos de seguridad','Seguridad',2),
 ('Botiquín','Seguridad',3),
 ('Gata','Seguridad',4),
 ('Llave de ruedas','Seguridad',5),
 ('Llanta(s) de emergencia','Seguridad',6),
 ('Conos','Seguridad',7),
 ('Cintas reflectivas','Seguridad',8),
 ('Matrícula','Documentos',10),
 ('SOAT','Documentos',11),
 ('Permiso de operación','Documentos',12),
 ('Tacógrafo / GPS','Documentos',13),
 ('Tapa de combustible','Exterior',20),
 ('Espejos','Exterior',21),
 ('Plumas (limpiaparabrisas)','Exterior',22),
 ('Luces','Exterior',23),
 ('Cadenas / fajas / chicotes de amarre','Carga',30);

-- Pide a la API de Supabase que relea las tablas y funciones nuevas.
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 007_unificada_fase1.sql
set client_min_messages = warning;
-- =====================================================================
-- 007 · Especificación unificada v1 · FASE 1
--       Roles nuevos (Maestro, Supervisor, Bodega, Técnico) + permisos
--       extra, y módulo Maestros (técnicos, tarifas, vehículos, clientes,
--       centros de costo, choferes, catálogo de trabajos por taller,
--       complejidad, sistemas preventivos, proveedores, listas, parámetros).
--
-- Sirve para las dos situaciones:
--   * Instalación nueva: va incluido en INSTALAR_TODO.sql.
--   * Base que ya está en uso: pegar SOLO 007 y luego 008 en el SQL Editor.
--     No borra nada. Convierte los roles anteriores así:
--       administrador → maestro · jefe_taller → supervisor · tecnico → tecnico
--       gerencia / consulta → supervisor INACTIVO (el maestro decide si lo activa).
-- PostgreSQL estándar. Lo propio de Supabase está en 008_supabase_v2.sql.
-- =====================================================================

-- ============================================================ 1. Roles y permisos
alter table usuarios drop constraint if exists usuarios_rol_check;
update usuarios set activo = false where rol in ('gerencia','consulta');
update usuarios set rol = case rol
    when 'administrador' then 'maestro'
    when 'jefe_taller'   then 'supervisor'
    when 'gerencia'      then 'supervisor'
    when 'consulta'      then 'supervisor'
    else rol end
 where rol in ('administrador','jefe_taller','gerencia','consulta');
alter table usuarios alter column rol set default 'tecnico';
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico'));

alter table usuarios add column if not exists permisos_extra text[] not null default '{}';
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos']::text[]);

-- ¿El usuario que opera tiene este permiso?
-- Permisos: operar_ot, bodega, aprobar_ajustes, gestion_personal, ver_costos, editar_catalogos, maestro.
--   Maestro    → todos.
--   Supervisor → operar_ot, gestion_personal.
--   Bodega     → bodega.
--   Técnico    → ninguno (solo lectura, sus observaciones y lo suyo).
--   + los permisos extra que el maestro le sume a cada persona.
create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
      from usuarios u where u.id = usuario_actual() and u.activo), false)
$$;

create or replace function es_maestro() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select rol = 'maestro' from usuarios where id = usuario_actual() and activo), false)
$$;

-- Técnico (ficha) vinculado al usuario que opera, si existe.
create or replace function tecnico_actual() returns uuid
language sql stable security definer set search_path = public as $$
  select id from tecnicos where usuario_id = usuario_actual() and activo limit 1
$$;

-- ============================================================ 2. Centros de costo y clientes
create table if not exists centros_costo (
  id               uuid primary key default gen_random_uuid(),
  codigo           text not null unique,
  nombre           text not null,
  costo_por_km     boolean not null default true,
  es_clientes      boolean not null default false,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists clientes (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  ruc              text unique,
  contacto         text,
  telefono         text,
  correo           text,
  observaciones    text,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- ============================================================ 3. Vehículos
alter table vehiculos drop constraint if exists vehiculos_estado_check;
update vehiculos set estado = 'parado' where estado in ('inactivo','baja');
alter table vehiculos add constraint vehiculos_estado_check
  check (estado in ('activo','parado','venta','tramite'));
alter table vehiculos add column if not exists nombre_hunter text;
alter table vehiculos add column if not exists estado_desde date;
alter table vehiculos add column if not exists propiedad text not null default 'propio';
alter table vehiculos add column if not exists cliente_id uuid references clientes(id);
alter table vehiculos add column if not exists centro_costo_id uuid references centros_costo(id);
alter table vehiculos add column if not exists fecha_ingreso_flota date;
alter table vehiculos drop constraint if exists vehiculos_propiedad_check;
alter table vehiculos add constraint vehiculos_propiedad_check check (propiedad in ('propio','rentado'));
alter table vehiculos drop constraint if exists vehiculos_rentado_cliente_check;
alter table vehiculos add constraint vehiculos_rentado_cliente_check check (propiedad = 'propio' or cliente_id is not null);
update vehiculos set fecha_ingreso_flota = make_date(anio, 1, 1) where fecha_ingreso_flota is null and anio between 1980 and 2100;
update vehiculos set estado_desde = coalesce(actualizado_en, creado_en)::date where estado_desde is null;

-- Historial de estados del vehículo (fechas de parada, venta, trámite).
create table if not exists historial_estados_vehiculo (
  id               uuid primary key default gen_random_uuid(),
  vehiculo_id      uuid not null references vehiculos(id),
  estado           text not null,
  desde            date not null,
  hasta            date,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create index if not exists historial_estados_vehiculo_veh on historial_estados_vehiculo (vehiculo_id, desde);

-- Rentado a cliente → su gasto va al centro de costo de clientes (MNTOPL3RAS).
-- Cambio de estado → se cierra el tramo anterior y se abre uno nuevo en el historial.
create or replace function tg_vehiculo_v2() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_cc uuid;
begin
  if new.propiedad = 'rentado' then
    select id into v_cc from centros_costo
     where codigo = (select valor from configuracion where clave = 'centro_costo_clientes');
    if v_cc is not null then new.centro_costo_id := v_cc; end if;
  end if;
  if tg_op = 'INSERT' then
    new.estado_desde := coalesce(new.estado_desde, current_date);
  elsif new.estado is distinct from old.estado and new.estado_desde is not distinct from old.estado_desde then
    new.estado_desde := current_date;  -- si no indicaron la fecha del cambio, se toma hoy
  end if;
  return new;
end $$;
drop trigger if exists t3_vehiculo_v2 on vehiculos;
create trigger t3_vehiculo_v2 before insert or update on vehiculos
  for each row execute function tg_vehiculo_v2();

create or replace function tg_vehiculo_historial() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' or new.estado is distinct from old.estado then
    update historial_estados_vehiculo set hasta = greatest(desde, new.estado_desde)
     where vehiculo_id = new.id and hasta is null;
    insert into historial_estados_vehiculo (vehiculo_id, estado, desde) values (new.id, new.estado, new.estado_desde);
  end if;
  return null;
end $$;
drop trigger if exists t8_vehiculo_historial on vehiculos;
create trigger t8_vehiculo_historial after insert or update on vehiculos
  for each row execute function tg_vehiculo_historial();

insert into historial_estados_vehiculo (vehiculo_id, estado, desde)
select v.id, v.estado, v.estado_desde from vehiculos v
 where not exists (select 1 from historial_estados_vehiculo h where h.vehiculo_id = v.id);

-- Plataformas DR (la especificación unificada las trata como plataformas).
update tipos_vehiculo set nombre = 'Plataforma (DR)', diagrama = 'plataforma'
 where prefijo_codigo = 'DR' and nombre = 'Recolector';

-- ============================================================ 4. Técnicos y tarifas
alter table tecnicos add column if not exists codigo text;
alter table tecnicos add column if not exists especialidad text not null default 'mecanica';
alter table tecnicos add column if not exists cargo text;
alter table tecnicos add column if not exists jornada_horas numeric(4,1) not null default 8;
alter table tecnicos add column if not exists fecha_ingreso date;
alter table tecnicos add column if not exists contacto_emergencia text;
alter table tecnicos drop constraint if exists tecnicos_especialidad_check;
alter table tecnicos add constraint tecnicos_especialidad_check check (especialidad in ('mecanica','soldadura','ambas'));
alter table tecnicos drop constraint if exists tecnicos_jornada_check;
alter table tecnicos add constraint tecnicos_jornada_check check (jornada_horas > 0 and jornada_horas <= 24);
update tecnicos t set especialidad = 'soldadura'
  from areas_taller a where a.id = t.area_taller_id and a.nombre ilike 'soldadura%' and t.codigo is null;
with x as (select id, row_number() over (order by creado_en, nombres) n from tecnicos where codigo is null)
update tecnicos t set codigo = 'T' || lpad((x.n + coalesce((select count(*) from tecnicos where codigo is not null), 0))::text, 2, '0')
  from x where x.id = t.id;
alter table tecnicos alter column codigo set not null;
create unique index if not exists tecnicos_codigo_unico on tecnicos (upper(codigo));

-- La tarifa es un costo: va en su propia tabla, que solo ve quien tiene "ver_costos".
create table if not exists tarifas_tecnico (
  id               uuid primary key default gen_random_uuid(),
  tecnico_id       uuid not null references tecnicos(id),
  tarifa_hora      numeric(10,2) not null check (tarifa_hora >= 0),
  vigente_desde    date not null default current_date,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists tarifas_tecnico_vigencia on tarifas_tecnico (tecnico_id, vigente_desde) where not anulado;

-- Tarifa interna por hora vigente en una fecha (para la mano de obra de la OT).
create or replace function tarifa_vigente(p_tecnico uuid, p_fecha date default current_date) returns numeric
language sql stable security invoker set search_path = public as $$
  select tarifa_hora from tarifas_tecnico
   where tecnico_id = p_tecnico and not anulado and vigente_desde <= p_fecha
   order by vigente_desde desc limit 1
$$;

-- ============================================================ 5. Catálogo de trabajos por taller
-- Sistema/componente (cápsula) → elemento → intervención (horas estándar).
alter table sistemas add column if not exists taller text not null default 'mecanica';
alter table sistemas add column if not exists icono text;
alter table sistemas add column if not exists descripcion text;
alter table sistemas add column if not exists aplica_complejidad boolean not null default true;
alter table sistemas drop constraint if exists sistemas_taller_check;
alter table sistemas add constraint sistemas_taller_check check (taller in ('mecanica','soldadura'));
alter table sistemas drop constraint if exists sistemas_nombre_key;
create unique index if not exists sistemas_taller_nombre on sistemas (taller, lower(nombre));

-- Sistemas del registro de componentes del kardex, con sus mismos parámetros.
create table if not exists sistemas_preventivos (
  id                   uuid primary key default gen_random_uuid(),
  codigo               text not null unique,
  nombre               text not null,
  modo                 text not null default 'km' check (modo in ('km','dias','falla')),
  intervalo_cabezal    numeric(10,1),
  intervalo_plataforma numeric(10,1),
  intervalo_montacarga numeric(10,1),
  dias_sin_km          integer,
  pct_prematuro        integer not null default 0,
  registro_automatico  boolean not null default false,
  incluye              text,
  excluye              text,
  km_incluye           text,
  km_excluye           text,
  motivos_falla        text,
  orden                integer not null default 0,
  activo               boolean not null default true,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id)
);

create table if not exists elementos (
  id               uuid primary key default gen_random_uuid(),
  sistema_id       uuid not null references sistemas(id),
  nombre           text not null,
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create unique index if not exists elementos_sistema_nombre on elementos (sistema_id, lower(nombre));

-- Las intervenciones son del componente (cápsula) y sirven para todos sus elementos,
-- igual que en la maqueta del coordinador de soldadura.
create table if not exists intervenciones (
  id                     uuid primary key default gen_random_uuid(),
  sistema_id             uuid not null references sistemas(id),
  nombre                 text not null,
  horas_estandar         numeric(6,2) not null check (horas_estandar >= 0),
  sistema_preventivo_id  uuid references sistemas_preventivos(id),
  orden                  integer not null default 0,
  activo                 boolean not null default true,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);
create unique index if not exists intervenciones_sistema_nombre on intervenciones (sistema_id, lower(nombre));

create table if not exists complejidades (
  id               uuid primary key default gen_random_uuid(),
  codigo           text not null unique,
  nombre           text not null,
  multiplicador    numeric(4,2) not null check (multiplicador > 0),
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- Vista plana del catálogo (para buscar, exportar y para las cápsulas de la Fase 2).
-- Se crea solo si no existe: la migración 010 la amplía y no debe perder columnas si 007 se vuelve a ejecutar.
do $vista$ begin
  if not exists (select 1 from pg_views where schemaname = 'public' and viewname = 'v_catalogo_trabajos') then
    execute $sql$create view v_catalogo_trabajos with (security_invoker = true) as
select s.taller, s.id as sistema_id, s.nombre as sistema, s.orden as sistema_orden, s.activo as sistema_activo,
       s.aplica_complejidad,
       (select count(*) from elementos e where e.sistema_id = s.id and e.activo) as elementos_activos,
       i.id as intervencion_id, i.nombre as intervencion, i.horas_estandar,
       i.orden as intervencion_orden, i.activo as intervencion_activo,
       p.codigo as sistema_preventivo, p.nombre as sistema_preventivo_nombre
  from sistemas s
  left join intervenciones i on i.sistema_id = s.id
  left join sistemas_preventivos p on p.id = i.sistema_preventivo_id$sql$;
  end if;
end $vista$;

-- ============================================================ 6. Proveedores y talleres externos
create table if not exists proveedores (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  ruc              text unique,
  tipo             text not null default 'repuestos' check (tipo in ('repuestos','taller_externo','ambos')),
  especialidad     text check (especialidad in ('mecanica','soldadura','ambas')),
  contacto         text,
  telefono         text,
  correo           text,
  direccion        text,
  observaciones    text,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- ============================================================ 7. Listas editables
create table if not exists listas_valores (
  id               uuid primary key default gen_random_uuid(),
  lista            text not null check (lista in ('causa_dano','motivo_imprevisto','motivo_no_realizado','motivo_descarte',
                                                  'tipo_novedad_personal','checklist_calidad',
                                                  'motivo_llanta','kit_embrague','frenos','aceite','inyeccion',
                                                  'criterio','estado_compra','estado_herramienta')),
  valor            text not null,
  descripcion      text,
  taller           text check (taller in ('mecanica','soldadura')),
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create unique index if not exists listas_valores_unico on listas_valores (lista, lower(valor), coalesce(taller, ''));

-- ============================================================ 7b. Clave de aprobación de ajustes
-- Una sola clave para aprobar ajustes de saldo del kardex (conteos, cierre, reabrir mes).
-- Se guarda cifrada y nadie la puede leer: solo se fija y se verifica con funciones.
create table if not exists clave_aprobacion (
  id               uuid primary key default gen_random_uuid(),
  clave_cifrada    text not null,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- ============================================================ 8. Vistas de apoyo
create or replace view v_vehiculos with (security_invoker = true) as
select v.*, t.prefijo_codigo, t.nombre as tipo_vehiculo, t.unidad_medida,
       c.nombre as cliente, cc.codigo as centro_costo, cc.costo_por_km,
       case when v.fecha_ingreso_flota is not null then
         (extract(year from age(current_date, v.fecha_ingreso_flota)) * 12
          + extract(month from age(current_date, v.fecha_ingreso_flota)))::int end as edad_meses
  from vehiculos v
  join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
  left join clientes c on c.id = v.cliente_id
  left join centros_costo cc on cc.id = v.centro_costo_id;

-- ============================================================ 9. Reglas comunes (auditoría, sin borrar, anulación)
-- Se puede volver a ejecutar en migraciones futuras: aplica las reglas a todas las tablas.
create or replace function aplicar_reglas_comunes() returns void
language plpgsql as $$
declare t record;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('drop trigger if exists t0_sin_borrar on %I', t.table_name);
    execute format('create trigger t0_sin_borrar before delete on %I for each row execute function tg_prohibir_borrado()', t.table_name);
    continue when t.table_name = 'bitacora_auditoria';
    execute format('drop trigger if exists t1_columnas_comunes on %I', t.table_name);
    execute format('create trigger t1_columnas_comunes before insert or update on %I for each row execute function tg_columnas_comunes()', t.table_name);
    execute format('drop trigger if exists t9_auditoria on %I', t.table_name);
    if t.table_name <> 'contadores_documento' then
      execute format('create trigger t9_auditoria after insert or update on %I for each row execute function tg_auditoria()', t.table_name);
    end if;
    if exists (select 1 from information_schema.columns
               where table_schema = 'public' and table_name = t.table_name and column_name = 'anulado') then
      execute format('drop trigger if exists t2_anulacion on %I', t.table_name);
      execute format('create trigger t2_anulacion before update on %I for each row execute function tg_anulacion()', t.table_name);
    end if;
  end loop;
end $$;
do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ============================================================ 10. Permisos (Row Level Security)
-- Reemplaza por completo las reglas del archivo 004.
do $$
declare t record;
  -- Solo el maestro modifica
  solo_maestro text[] := array['configuracion','areas_taller','tipos_vehiculo','configuraciones_ejes','categorias_gasto',
                               'items_checklist','tecnicos','centros_costo','complejidades','sistemas_preventivos'];
  -- Maestro o quien tenga el permiso extra "editar_catalogos"
  catalogos text[] := array['vehiculos','conductores','clientes','proveedores','sistemas','elementos','intervenciones',
                            'listas_valores','repuestos'];
  -- Operación del taller (maestro, supervisor o permiso operar_ot)
  operativas text[] := array['actas_recepcion','checklist_recepcion','actas_entrega','checklist_entrega','danos_vehiculo',
                             'archivos','ordenes_trabajo','lineas_trabajo','registros_horas','historial_estados_ot'];
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('alter table %I enable row level security', t.table_name);
    execute format('drop policy if exists leer on %I', t.table_name);
    execute format('drop policy if exists crear on %I', t.table_name);
    execute format('drop policy if exists modificar on %I', t.table_name);

    if t.table_name in ('bitacora_auditoria','respaldos') then
      execute format($p$create policy leer on %I for select to authenticated using (es_maestro())$p$, t.table_name);
      continue;
    end if;
    continue when t.table_name in ('contadores_documento','clave_aprobacion');  -- solo a través de funciones

    if t.table_name = 'tarifas_tecnico' then
      execute $p$create policy leer on tarifas_tecnico for select to authenticated using (tiene_permiso('ver_costos'))$p$;
      execute $p$create policy crear on tarifas_tecnico for insert to authenticated with check (es_maestro())$p$;
      execute $p$create policy modificar on tarifas_tecnico for update to authenticated using (es_maestro())$p$;
      continue;
    end if;

    execute format($p$create policy leer on %I for select to authenticated using (rol_actual() is not null)$p$, t.table_name);

    if t.table_name = 'usuarios' then
      execute $p$create policy modificar on usuarios for update to authenticated using (es_maestro()) with check (es_maestro())$p$;
    elsif t.table_name = any(solo_maestro) then
      execute format($p$create policy crear on %I for insert to authenticated with check (es_maestro())$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated using (es_maestro())$p$, t.table_name);
    elsif t.table_name = any(catalogos) then
      execute format($p$create policy crear on %I for insert to authenticated with check (tiene_permiso('editar_catalogos'))$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated using (tiene_permiso('editar_catalogos'))$p$, t.table_name);
    elsif t.table_name = any(operativas) then
      execute format($p$create policy crear on %I for insert to authenticated with check (tiene_permiso('operar_ot'))$p$, t.table_name);
      execute format($p$create policy modificar on %I for update to authenticated using (tiene_permiso('operar_ot'))$p$, t.table_name);
    elsif t.table_name = 'repuestos_linea' then
      execute $p$create policy crear on repuestos_linea for insert to authenticated with check (tiene_permiso('operar_ot') or tiene_permiso('bodega'))$p$;
      execute $p$create policy modificar on repuestos_linea for update to authenticated using (tiene_permiso('operar_ot') or tiene_permiso('bodega'))$p$;
    elsif t.table_name = 'comentarios_ot' then
      -- Observaciones: el supervisor siempre; el técnico solo en OT donde está asignado. No se editan.
      execute $p$create policy crear on comentarios_ot for insert to authenticated with check (
        tiene_permiso('operar_ot') or exists (
          select 1 from lineas_trabajo l join tecnicos te on te.id = l.tecnico_id
           where l.orden_trabajo_id = comentarios_ot.orden_trabajo_id and not l.anulado and te.usuario_id = usuario_actual()))$p$;
      execute $p$create policy modificar on comentarios_ot for update to authenticated using (tiene_permiso('operar_ot'))$p$;
    end if;
    -- historial_estados_vehiculo: solo lectura; lo llena el disparador.
  end loop;
end $$;

-- ============================================================ 11. Funciones de negocio con los roles nuevos
create or replace function rol_actual() returns text
language sql stable security definer set search_path = public as $$
  select rol from usuarios where id = usuario_actual() and activo
$$;

create or replace function registrar_acta(p_tipo text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_veh vehiculos; v_id uuid; v_num text; v_estado text; v_item jsonb; v_dano jsonb;
begin
  if p_tipo not in ('recepcion','entrega') then raise exception 'Tipo de acta no válido.'; end if;
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede registrar actas.'; end if;
  if p_tipo = 'recepcion' then
    select id, numero, estado into v_id, v_num, v_estado from actas_recepcion where id_local = (p->>'id_local')::uuid;
  else
    select id, numero, estado into v_id, v_num, v_estado from actas_entrega where id_local = (p->>'id_local')::uuid;
  end if;
  if v_id is not null then
    return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'estado', v_estado);
  end if;

  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if not found then raise exception 'Vehículo no encontrado.'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).',
      p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;

  if p_tipo = 'recepcion' then
    insert into actas_recepcion (numero, id_local, vehiculo_id, conductor_id, recibido_por, fecha_hora,
           lectura, lectura_hunter, combustible, motivo, observaciones)
    values (siguiente_numero('AR'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid,
            usuario_actual(), coalesce((p->>'fecha_hora')::timestamptz, now()),
            (p->>'lectura')::numeric, (p->>'lectura_hunter')::numeric, p->>'combustible',
            p->>'motivo', p->>'observaciones')
    returning id, numero, estado into v_id, v_num, v_estado;
  else
    insert into actas_entrega (numero, id_local, vehiculo_id, conductor_id, entregado_por, fecha_hora,
           lectura, combustible, motivo, observaciones)
    values (siguiente_numero('AE'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid,
            usuario_actual(), coalesce((p->>'fecha_hora')::timestamptz, now()),
            (p->>'lectura')::numeric, p->>'combustible', p->>'motivo', p->>'observaciones')
    returning id, numero, estado into v_id, v_num, v_estado;
  end if;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if p_tipo = 'recepcion' then
      insert into checklist_recepcion (acta_recepcion_id, item_checklist_id, resultado, observacion)
      values (v_id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    else
      insert into checklist_entrega (acta_entrega_id, item_checklist_id, resultado, observacion)
      values (v_id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, acta_recepcion_id, acta_entrega_id, numero_marca, vista,
           posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, case when p_tipo = 'recepcion' then v_id end, case when p_tipo = 'entrega' then v_id end,
            (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'estado', v_estado);
end $$;

create or replace function firmar_acta(p_tipo text, p_acta uuid, p_ruta_firma_conductor text, p_ruta_firma_responsable text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_num text; v_estado text; v_veh uuid; v_cond uuid; v_lect numeric; v_fecha timestamptz;
        v_tabla text := case when p_tipo = 'recepcion' then 'actas_recepcion' else 'actas_entrega' end;
        v_f1 uuid; v_f2 uuid;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede firmar actas.'; end if;
  if p_tipo = 'recepcion' then
    select numero, estado, vehiculo_id, conductor_id, lectura, fecha_hora into v_num, v_estado, v_veh, v_cond, v_lect, v_fecha
      from actas_recepcion where id = p_acta for update;
  elsif p_tipo = 'entrega' then
    select numero, estado, vehiculo_id, conductor_id, lectura, fecha_hora into v_num, v_estado, v_veh, v_cond, v_lect, v_fecha
      from actas_entrega where id = p_acta for update;
  else raise exception 'Tipo de acta no válido.';
  end if;
  if v_num is null then raise exception 'Acta no encontrada.'; end if;
  if v_estado = 'firmada' then return jsonb_build_object('acta_numero', v_num); end if;
  if coalesce(p_ruta_firma_conductor,'') = '' or coalesce(p_ruta_firma_responsable,'') = '' then
    raise exception 'Faltan las firmas del conductor y del responsable.';
  end if;

  insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id, usuario_id)
  values ('firma','firma_conductor', p_ruta_firma_conductor, 'image/png', v_tabla, p_acta, usuario_actual())
  on conflict (ruta) do update set ruta = excluded.ruta returning id into v_f1;
  insert into archivos (tipo, categoria, ruta, tipo_mime, tabla_origen, registro_origen_id, usuario_id)
  values ('firma', case when p_tipo = 'recepcion' then 'firma_recibe' else 'firma_entrega' end,
          p_ruta_firma_responsable, 'image/png', v_tabla, p_acta, usuario_actual())
  on conflict (ruta) do update set ruta = excluded.ruta returning id into v_f2;

  if p_tipo = 'recepcion' then
    update actas_recepcion set estado = 'firmada', firma_conductor_id = v_f1, firma_recibe_id = v_f2 where id = p_acta;
    update vehiculos set conductor_asignado_id = null where id = v_veh and conductor_asignado_id = v_cond;
  else
    update actas_entrega set estado = 'firmada', firma_conductor_id = v_f1, firma_entrega_id = v_f2 where id = p_acta;
    update vehiculos set conductor_asignado_id = v_cond where id = v_veh;
  end if;
  update vehiculos set lectura_actual = v_lect, lectura_actual_fecha = v_fecha
   where id = v_veh and lectura_actual <= v_lect;
  return jsonb_build_object('acta_numero', v_num);
end $$;

create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if not found then raise exception 'Vehículo no encontrado.'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).',
      p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;
  select numero into v_abierta from ordenes_trabajo
   where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
  if v_abierta is not null then
    raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
  end if;
  insert into ordenes_trabajo (numero, id_local, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, v_veh.id, (p->>'conductor_id')::uuid, (p->>'lectura')::numeric,
          p->>'motivo_ingreso', p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'supervisor' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()))
  returning * into v_ot;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura
   where id = v_veh.id and lectura_actual <= v_ot.lectura;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text default null)
returns void language plpgsql set search_path = public as $$
declare v_ot ordenes_trabajo;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor puede cambiar el estado de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if p_estado in ('listo_entrega','entregado') and exists (
       select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
    raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
      case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
  end if;
  if p_estado = 'entregado' and not exists (
       select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado) then
    raise exception 'La OT no tiene trabajos registrados. Agregue al menos uno o anule la OT.';
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = (select coalesce(sum(h.horas),0) from registros_horas h
                                 join lineas_trabajo l on l.id = h.linea_trabajo_id
                                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado)
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $$;

-- ============================================================ 12. Datos iniciales de la Fase 1
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('dias_retrabajo','90','numero','Si la misma unidad vuelve por el mismo trabajo antes de estos días, cuenta como retrabajo.'),
 ('umbral_renovado_pct','55','numero','Si renovar cuesta más que este % de una pieza nueva, conviene fabricar o comprar nueva.'),
 ('periodo_produccion_dia_corte','24','numero','Día de corte del período de producción (del 24 al 24).'),
 ('centro_costo_clientes','MNTOPL3RAS','texto','Centro de costo al que se carga el gasto de unidades rentadas a clientes.'),
 ('max_ausentes_por_taller','2','numero','Alerta del calendario si en un día faltan más técnicos que esto en un mismo taller.'),
 ('dias_vacaciones_anuales','15','numero','Días de vacaciones que gana cada técnico por año trabajado.'),
 ('monto_aprobacion_maestro','1000','numero','Cotizaciones de terceros sobre este monto requieren además la aprobación del maestro.'),
 ('preventivo_ventana_dias','60','numero','Preventivos: días de km de Hunter que se usan para el promedio de km por día.'),
 ('preventivo_tope_dias','365','numero','Preventivos: si el pronóstico pasa de estos días, la unidad se marca “Bajo uso”.'),
 ('preventivo_aviso_proximo_dias','30','numero','Preventivos: se avisa “Próximo” cuando faltan estos días o menos.')
on conflict (clave) do nothing;
update configuracion set descripcion = 'Cotizaciones de terceros con subtotal hasta este valor las aprueba el supervisor; más, el maestro.'
 where clave = 'limite_aprobacion_jefe';

insert into centros_costo (codigo, nombre, costo_por_km, es_clientes) values
 ('MNTOPL3RAS','Unidades de clientes / terceros', false, true)
on conflict (codigo) do nothing;

insert into complejidades (codigo, nombre, multiplicador, orden) values
 ('leve','Leve',0.8,1), ('moderado','Moderado',1.0,2), ('grave','Grave',1.4,3)
on conflict (codigo) do nothing;

-- Los 8 sistemas del registro de componentes del kardex, con sus mismos valores.
insert into sistemas_preventivos (codigo, nombre, modo, intervalo_cabezal, intervalo_plataforma, intervalo_montacarga,
       dias_sin_km, pct_prematuro, registro_automatico, incluye, excluye, km_incluye, km_excluye, motivos_falla, orden) values
 ('aceite','Aceite motor','km',10000,6000,0,60,60,false,'FILTRO ACEITE, FLT ACEITE','CAJA',
   'ACEITE MOTOR, FILTRO, FLT, COMBUSTIBLE SECUNDARIO','CAJA, CORONA, HIDRAULICO, TRANSMISION, DIFERENCIAL',null,1),
 ('caja','Caja y corona','km',25000,25000,0,180,60,false,
   'ACEITE CAJA, ACEITE DE CAJA, ACEITE CORONA, ACEITE DE CORONA, ACEITE TRANSMISION, ACEITE DIFERENCIAL','',
   'ACEITE CAJA, ACEITE DE CAJA, ACEITE CORONA, ACEITE DE CORONA, ACEITE TRANSMISION, ACEITE DIFERENCIAL','',null,2),
 ('embrague','Kit de embrague','km',40000,40000,0,365,60,true,
   'KIT EMBRAGUE, KIT DE EMBRAGUE, DISCO DE EMBRAGUE, PLATO DE EMBRAGUE, FORRO EMBRAGUE, FORRO DE EMBRAGUE','VENTILADOR',null,null,null,3),
 ('frenos','Frenos (zapatas)','km',35000,35000,0,180,60,true,
   'ZAPATA, FORRO DE FRENO, BANDA DE FRENO, PASTILLAS DE FRENO','MOTO, TEMPLADOR, PERNO, RESORTE',null,null,null,4),
 ('llantas','Llantas','dias',365,365,365,365,0,false,'LLANTA','VALVULA, PARCHE',null,null,'REVENTADA, CORTADA, PERFORADA, CHICHON',5),
 ('radiador','Radiador','falla',null,null,null,0,0,true,'RADIADOR','TAPA, MANGUERA, REFRIGERANTE, AGUA, ABRAZADERA',null,null,null,6),
 ('inyeccion','Inyección','falla',null,null,null,0,0,true,'INYECTOR, BOMBA INYEC, BOMBA DE INYEC','CAÑERIA, CANERIA, TUBERIA, SELLO, TOBERA',null,null,null,7),
 ('baterias','Baterías','dias',365,365,365,365,50,true,'BATERIA','BORNE, TERMINAL, CABLE, AGUA, CARGADOR',null,null,null,8)
on conflict (codigo) do nothing;

-- Sistemas existentes → cápsulas de mecánica con los nombres de la especificación.
update sistemas set nombre = 'Embrague y caja' where nombre = 'Caja' and taller = 'mecanica'
  and not exists (select 1 from sistemas where lower(nombre) = 'embrague y caja');
update sistemas set nombre = 'Corona / diferencial' where nombre = 'Corona'
  and not exists (select 1 from sistemas where lower(nombre) = 'corona / diferencial');
update sistemas set nombre = 'Sistema eléctrico' where nombre = 'Eléctrico'
  and not exists (select 1 from sistemas where lower(nombre) = 'sistema eléctrico');
update sistemas set activo = false where nombre in ('Embrague','Carrocería','Plataforma','Lavado','Otros') and taller = 'mecanica';

insert into sistemas (taller, nombre, icono, orden, aplica_complejidad)
select x.taller, x.nombre, x.icono, x.orden, x.compl from (values
 ('mecanica','Motor','fa-gears',1,true), ('mecanica','Sistema eléctrico','fa-bolt',2,true), ('mecanica','Frenos','fa-circle-stop',3,true),
 ('mecanica','Suspensión','fa-arrows-up-down',4,true), ('mecanica','Dirección','fa-dharmachakra',5,true), ('mecanica','Embrague y caja','fa-gear',6,true),
 ('mecanica','Corona / diferencial','fa-cog',7,true), ('mecanica','Refrigeración','fa-temperature-low',8,true),
 ('mecanica','Inyección y combustible','fa-gas-pump',9,true), ('mecanica','Sistema neumático (aire)','fa-wind',10,true),
 ('mecanica','Llantas','fa-circle-dot',11,true), ('mecanica','Lubricación / preventivo','fa-oil-can',12,true),
 ('soldadura','Compuertas','fa-bars-staggered',1,true), ('soldadura','Perfiles','fa-table-cells-large',2,true),
 ('soldadura','Travesaños','fa-grip-lines',3,true), ('soldadura','Tanque de lixiviados','fa-box-archive',4,false),
 ('soldadura','Cabina','fa-warehouse',5,true), ('soldadura','UPN','fa-microchip',6,true),
 ('soldadura','Portallantas','fa-circle-dot',7,true), ('soldadura','Escalerillas','fa-stairs',8,true)
) as x(taller, nombre, icono, orden, compl)
where not exists (select 1 from sistemas s where s.taller = x.taller and lower(s.nombre) = lower(x.nombre));
update sistemas s set icono = x.icono, orden = x.orden from (values
 ('Motor','fa-gears',1), ('Sistema eléctrico','fa-bolt',2), ('Frenos','fa-circle-stop',3), ('Suspensión','fa-arrows-up-down',4),
 ('Dirección','fa-dharmachakra',5), ('Embrague y caja','fa-gear',6), ('Corona / diferencial','fa-cog',7), ('Llantas','fa-circle-dot',11)
) as x(nombre, icono, orden) where s.taller = 'mecanica' and s.nombre = x.nombre and (s.icono is null or s.icono not like 'fa-%');

-- Catálogo inicial de soldadura: el de la maqueta del coordinador (editable en Maestros).
insert into elementos (sistema_id, nombre, orden)
select s.id, x.elemento, x.orden from (values
 ('Compuertas','Parantes',1), ('Compuertas','Bisagras',2), ('Compuertas','Orejas de compuertas',3), ('Compuertas','Pin con cadena',4),
 ('Perfiles','Perfil lateral',1), ('Perfiles','Perfil superior',2), ('Perfiles','Perfil inferior',3), ('Perfiles','Base de luz',4),
 ('Travesaños','Chasis falso',1), ('Travesaños','Travesaños',2), ('Travesaños','Guardalodos',3),
 ('Tanque de lixiviados','Válvulas',1), ('Tanque de lixiviados','Mangueras',2), ('Tanque de lixiviados','Defogue',3), ('Tanque de lixiviados','Conexiones',4),
 ('Cabina','Estructura',1), ('Cabina','Parches de cabina',2), ('Cabina','Soportes',3),
 ('UPN','Perfil UPN 100',1), ('UPN','Perfil UPN 120',2), ('UPN','Perfil UPN 150',3)
) as x(sistema, elemento, orden)
join sistemas s on s.taller = 'soldadura' and s.nombre = x.sistema
where not exists (select 1 from elementos e where e.sistema_id = s.id and lower(e.nombre) = lower(x.elemento));

insert into intervenciones (sistema_id, nombre, horas_estandar, orden)
select s.id, x.intervencion, x.horas, x.orden from (values
 ('Compuertas','Resoldar',0.5,1), ('Compuertas','Reparar soporte',1.0,2), ('Compuertas','Fabricar',2.5,3), ('Compuertas','Reponer',1.5,4),
 ('Compuertas','Reparar pin',0.4,5), ('Compuertas','Reparar cadena',0.3,6), ('Compuertas','Reponer cadena',0.4,7), ('Compuertas','Reponer conjunto',2.0,8),
 ('Perfiles','Reparación de perfil',1.2,1), ('Perfiles','Colocación de parche',0.8,2), ('Perfiles','Reposición de sección',2.0,3),
 ('Perfiles','Reparación de base de luz de ruta',0.6,4),
 ('Travesaños','Reparar',1.5,1), ('Travesaños','Enderezar',1.2,2), ('Travesaños','Reforzar',2.0,3), ('Travesaños','Fabricar',3.0,4), ('Travesaños','Reponer',2.5,5),
 ('Tanque de lixiviados','Cambio de manguera',0.8,1), ('Tanque de lixiviados','Reparación de válvula',1.2,2), ('Tanque de lixiviados','Reposición de válvula',1.5,3),
 ('Tanque de lixiviados','Reparación de defogue',1.0,4), ('Tanque de lixiviados','Reparación de conexiones',0.9,5),
 ('Cabina','Reparación de cabina',2.5,1), ('Cabina','Colocación de parches',1.2,2), ('Cabina','Reparación de estructura',3.5,3),
 ('UPN','Enderezar',1.5,1), ('UPN','Reparar',1.8,2), ('UPN','Reforzar',2.2,3), ('UPN','Reponer',3.0,4)
) as x(sistema, intervencion, horas, orden)
join sistemas s on s.taller = 'soldadura' and s.nombre = x.sistema
where not exists (select 1 from intervenciones i where i.sistema_id = s.id and lower(i.nombre) = lower(x.intervencion));

insert into listas_valores (lista, valor, taller, orden)
select x.lista, x.valor, x.taller, x.orden from (values
 ('causa_dano','Corrosión',null,1), ('causa_dano','Golpe',null,2), ('causa_dano','Fatiga',null,3),
 ('causa_dano','Sobrecarga',null,4), ('causa_dano','Desgaste',null,5), ('causa_dano','Fabricación nueva',null,6),
 ('causa_dano','Mejora',null,7),
 ('motivo_imprevisto','Falta de repuesto o material',null,1), ('motivo_imprevisto','Espera de herramienta o equipo',null,2),
 ('motivo_imprevisto','Falta de energía o aire comprimido',null,3), ('motivo_imprevisto','Reasignado a otra urgencia',null,4),
 ('motivo_imprevisto','Espera de autorización',null,5), ('motivo_imprevisto','Pieza agripada o daño oculto',null,6),
 ('motivo_imprevisto','Otro',null,9),
 ('motivo_no_realizado','Sin repuesto en bodega',null,1), ('motivo_no_realizado','Sin autorización',null,2),
 ('motivo_no_realizado','La unidad debía salir',null,3), ('motivo_no_realizado','Requiere taller externo',null,4),
 ('motivo_no_realizado','Otro',null,9),
 ('motivo_descarte','No se encontró la falla',null,1), ('motivo_descarte','Duplicado',null,2),
 ('motivo_descarte','No corresponde',null,3), ('motivo_descarte','Otro',null,9),
 ('tipo_novedad_personal','Permiso',null,1), ('tipo_novedad_personal','Capacitación',null,2),
 ('tipo_novedad_personal','Calamidad doméstica',null,3), ('tipo_novedad_personal','Llamado de atención',null,4),
 ('tipo_novedad_personal','Reconocimiento',null,5),
 ('checklist_calidad','Prueba de ruta realizada','mecanica',1), ('checklist_calidad','Sin fugas (aceite, aire, refrigerante)','mecanica',2),
 ('checklist_calidad','Torque de ruedas verificado','mecanica',3), ('checklist_calidad','Sin testigos encendidos en tablero','mecanica',4),
 ('checklist_calidad','Cordones de soldadura completos y limpios','soldadura',1), ('checklist_calidad','Escoria y salpicaduras retiradas','soldadura',2),
 ('checklist_calidad','Pintura o anticorrosivo aplicado','soldadura',3), ('checklist_calidad','Medidas y escuadra verificadas','soldadura',4),
 ('motivo_llanta','DESGASTE',null,1), ('motivo_llanta','REVENTADA',null,2), ('motivo_llanta','CORTADA/CHICHON',null,3),
 ('motivo_llanta','PERFORADA',null,4), ('motivo_llanta','POR FIN DE VIDA UTIL',null,5),
 ('kit_embrague','COMPLETO',null,1), ('kit_embrague','PLATO',null,2), ('kit_embrague','VOLANTE',null,3),
 ('frenos','ZAPATAS DELANTERAS',null,1), ('frenos','ZAPATAS POSTERIORES',null,2), ('frenos','ZAPATAS COMPLETAS',null,3),
 ('aceite','MOTOR',null,1), ('aceite','CAJA',null,2), ('aceite','CORONA',null,3), ('aceite','CAJA Y CORONA',null,4),
 ('inyeccion','BOMBA',null,1), ('inyeccion','INYECTORES',null,2), ('inyeccion','BOMBA E INYECTORES',null,3),
 ('criterio','OK',null,1), ('criterio','AJUSTAR',null,2), ('criterio','ELIMINAR CODIGO',null,3),
 ('estado_compra','Pendiente',null,1), ('estado_compra','Recibido',null,2), ('estado_compra','Anulada',null,3),
 ('estado_herramienta','PENDIENTE',null,1), ('estado_herramienta','RECIBIDO',null,2)
) as x(lista, valor, taller, orden)
where not exists (select 1 from listas_valores l where l.lista = x.lista and lower(l.valor) = lower(x.valor)
                    and coalesce(l.taller,'') = coalesce(x.taller,''));

-- ============================================================ 12b. Funciones de Maestros
-- El maestro define o cambia la clave de aprobación (mínimo 4 caracteres).
create or replace function fijar_clave_aprobacion(p_nueva text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not es_maestro() then raise exception 'Solo el maestro puede definir la clave de aprobación.'; end if;
  if length(coalesce(p_nueva, '')) < 4 then raise exception 'La clave debe tener al menos 4 caracteres.'; end if;
  if exists (select 1 from clave_aprobacion) then
    update clave_aprobacion set clave_cifrada = crypt(p_nueva, gen_salt('bf'));
  else
    insert into clave_aprobacion (clave_cifrada) values (crypt(p_nueva, gen_salt('bf')));
  end if;
end $$;

-- ¿Está definida? ¿Quién y cuándo? (sin mostrar la clave)
create or replace function estado_clave_aprobacion() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_build_object('definida', true,
            'por', (select nombre_completo from usuarios where id = coalesce(c.actualizado_por, c.creado_por)),
            'en', coalesce(c.actualizado_en, c.creado_en)) from clave_aprobacion c limit 1),
         jsonb_build_object('definida', false))
$$;

-- Verifica la clave (la usará el kardex en la Fase 3). Exige el permiso aprobar_ajustes.
create or replace function verificar_clave_aprobacion(p_clave text) returns boolean
language plpgsql stable security definer set search_path = public, extensions as $$
declare v text;
begin
  if not tiene_permiso('aprobar_ajustes') then raise exception 'Su usuario no tiene el permiso de aprobar ajustes.'; end if;
  select clave_cifrada into v from clave_aprobacion limit 1;
  if v is null then raise exception 'Aún no hay clave de aprobación. El maestro debe definirla en Maestros → Parámetros.'; end if;
  return crypt(coalesce(p_clave, ''), v) = v;
end $$;

-- El técnico actualiza solo su teléfono y su contacto de emergencia.
create or replace function actualizar_mis_datos(p_telefono text, p_contacto_emergencia text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if tecnico_actual() is null then raise exception 'Su usuario no está vinculado a una ficha de técnico.'; end if;
  update tecnicos set telefono = nullif(trim(p_telefono), ''), contacto_emergencia = nullif(trim(p_contacto_emergencia), '')
   where id = tecnico_actual();
end $$;

-- ============================================================ 13. Accesos de la API
grant execute on function tiene_permiso(text), es_maestro(), tecnico_actual(), tarifa_vigente(uuid,date),
      fijar_clave_aprobacion(text), estado_clave_aprobacion(), verificar_clave_aprobacion(text),
      actualizar_mis_datos(text,text) to authenticated;
revoke execute on function fijar_clave_aprobacion(text), estado_clave_aprobacion(), verificar_clave_aprobacion(text),
      actualizar_mis_datos(text,text) from public, anon;
revoke execute on function aplicar_reglas_comunes() from public;
grant select on v_catalogo_trabajos, v_vehiculos to authenticated;
revoke all on all tables in schema public from anon;
revoke execute on function registrar_acta(text,jsonb), firmar_acta(text,uuid,text,text), abrir_ot(jsonb),
       cambiar_estado_ot(uuid,text,text), siguiente_numero(text) from public, anon;

-- ============================================================ 14. Diccionario de datos (descripciones)
comment on column usuarios.rol is 'maestro | supervisor (asesor de servicios / jefe de patio) | bodega | tecnico.';
comment on column usuarios.permisos_extra is 'Permisos sumados a la persona además de su rol: bodega, aprobar_ajustes, gestion_personal, ver_costos, editar_catalogos.';

comment on table centros_costo is 'Centros de costo a los que se carga el gasto de los vehículos.';
comment on column centros_costo.codigo is 'Código contable, ej. MNTOPL3RAS.';
comment on column centros_costo.nombre is 'Nombre descriptivo.';
comment on column centros_costo.costo_por_km is 'Sí = sus vehículos entran al reporte de costo por km de mecánica.';
comment on column centros_costo.es_clientes is 'Sí = centro de las unidades rentadas a clientes (se concilia y cobra).';
comment on column centros_costo.activo is 'No = ya no se usa. Nunca se borra.';

comment on table clientes is 'Clientes a quienes se renta unidades o se atiende en el taller; se les factura cada cierto tiempo.';
comment on column clientes.nombre is 'Razón social o nombre.';
comment on column clientes.ruc is 'RUC o cédula.';
comment on column clientes.contacto is 'Persona de contacto.';
comment on column clientes.telefono is 'Teléfono de contacto.';
comment on column clientes.correo is 'Correo para enviar la conciliación.';
comment on column clientes.observaciones is 'Notas libres.';
comment on column clientes.activo is 'No = ya no se atiende. Nunca se borra.';

comment on column vehiculos.estado is 'activo | parado | venta | tramite (los mismos estados de la flota del kardex).';
comment on column vehiculos.nombre_hunter is 'Nombre de la columna de esta unidad en el reporte de odómetro de Hunter (ej. DC001--GBP1502). Sirve para cargar los km diarios.';
comment on column vehiculos.estado_desde is 'Fecha desde la que el vehículo está en el estado actual.';
comment on column vehiculos.propiedad is 'propio | rentado (unidad rentada a un cliente).';
comment on column vehiculos.cliente_id is 'Cliente al que está rentada la unidad (obligatorio si es rentada).';
comment on column vehiculos.centro_costo_id is 'Centro de costo del gasto. Las rentadas van siempre al centro de clientes (MNTOPL3RAS).';
comment on column vehiculos.fecha_ingreso_flota is 'Mes y año en que la unidad ingresó a la flota (día 1). Sirve para calcular la edad.';

comment on table historial_estados_vehiculo is 'Tramos de cada estado del vehículo (activo, parado, venta, trámite) con sus fechas. Lo llena el sistema.';
comment on column historial_estados_vehiculo.vehiculo_id is 'Vehículo.';
comment on column historial_estados_vehiculo.estado is 'Estado en ese tramo.';
comment on column historial_estados_vehiculo.desde is 'Inicio del tramo.';
comment on column historial_estados_vehiculo.hasta is 'Fin del tramo (vacío = estado actual).';

comment on column tecnicos.codigo is 'Código corto del técnico (ej. T01). Aparece en sus observaciones y en la producción.';
comment on column tecnicos.especialidad is 'mecanica | soldadura | ambas.';
comment on column tecnicos.cargo is 'Cargo (ej. mecánico A, soldador, ayudante).';
comment on column tecnicos.jornada_horas is 'Horas de trabajo por día. Base de las horas disponibles.';
comment on column tecnicos.contacto_emergencia is 'Contacto autorizado para emergencias. Lo puede editar el propio técnico.';
comment on column tecnicos.fecha_ingreso is 'Fecha de ingreso a la empresa (para el saldo de vacaciones).';
comment on column tecnicos.area_taller_id is 'Área anterior (Fase 1 antigua). Se reemplaza por especialidad.';

comment on table tarifas_tecnico is 'Tarifa interna por hora de cada técnico, con su fecha de vigencia. Solo la ve quien tiene el permiso ver_costos.';
comment on column tarifas_tecnico.tecnico_id is 'Técnico.';
comment on column tarifas_tecnico.tarifa_hora is 'Costo interno por hora (USD).';
comment on column tarifas_tecnico.vigente_desde is 'Desde qué fecha rige esta tarifa.';
comment on column tarifas_tecnico.observacion is 'Motivo del cambio de tarifa.';

comment on table sistemas is 'Sistemas o componentes de cada taller. Cada uno es una cápsula en los ambientes Mecánica y Soldadura.';
comment on column sistemas.taller is 'mecanica | soldadura.';
comment on column sistemas.icono is 'Ícono de la cápsula (nombre de Font Awesome, ej. fa-gears).';
comment on column sistemas.aplica_complejidad is 'Sí = sus trabajos se multiplican por la complejidad (leve, moderado, grave). Ej.: Tanque de lixiviados no.';
comment on column sistemas.descripcion is 'Ayuda breve que se muestra en la cápsula.';

comment on table sistemas_preventivos is 'Sistemas del registro de componentes y pronóstico del kardex, con sus intervalos. Son los “intervalos preventivos” de Parámetros.';
comment on column sistemas_preventivos.codigo is 'Código corto: aceite, caja, embrague, frenos, llantas, radiador, inyeccion, baterias.';
comment on column sistemas_preventivos.nombre is 'Nombre visible.';
comment on column sistemas_preventivos.modo is 'km (por kilometraje) | dias (por tiempo) | falla (frecuencia de daños).';
comment on column sistemas_preventivos.intervalo_cabezal is 'Intervalo para cabezales (DC): km si el modo es km, días si es dias.';
comment on column sistemas_preventivos.intervalo_plataforma is 'Intervalo para plataformas (DP/DR).';
comment on column sistemas_preventivos.intervalo_montacarga is 'Intervalo para montacargas (0 = se calcula por tiempo, no tienen km en Hunter).';
comment on column sistemas_preventivos.dias_sin_km is 'Días que se usan cuando la unidad no tiene km de Hunter.';
comment on column sistemas_preventivos.pct_prematuro is 'Se marca prematuro si el cambio se hizo antes de este % del intervalo (0 = no medir).';
comment on column sistemas_preventivos.registro_automatico is 'Sí = todo despacho con estas palabras cuenta como cambio sin confirmar.';
comment on column sistemas_preventivos.incluye is 'Sugerir como cambio si el artículo incluye estas palabras (separadas por coma).';
comment on column sistemas_preventivos.excluye is '…y no incluye estas palabras.';
comment on column sistemas_preventivos.km_incluye is 'Registro automático por km: el artículo incluye estas palabras y la salida trae km.';
comment on column sistemas_preventivos.km_excluye is '…y no incluye estas palabras.';
comment on column sistemas_preventivos.motivos_falla is 'Motivos que cuentan como falla y no como desgaste (llantas).';
comment on column sistemas_preventivos.orden is 'Orden en las listas.';
comment on column sistemas_preventivos.activo is 'No = ya no se usa.';

comment on table elementos is 'Elementos de cada sistema/cápsula (ej. Compuertas → bisagra).';
comment on column elementos.sistema_id is 'Sistema o cápsula al que pertenece.';
comment on column elementos.nombre is 'Nombre del elemento.';
comment on column elementos.orden is 'Orden en la pantalla.';
comment on column elementos.activo is 'No = ya no aparece para nuevos trabajos. Nunca se borra.';

comment on table intervenciones is 'Intervenciones de cada componente (cápsula), con su tiempo estándar en horas-hombre totales. Sirven para todos los elementos del componente.';
comment on column intervenciones.sistema_id is 'Componente (cápsula) al que pertenece.';
comment on column intervenciones.nombre is 'Nombre de la intervención (ej. Resoldar, Enderezar, Reponer).';
comment on column intervenciones.horas_estandar is 'Horas-hombre totales del trabajo. Si exige dos personas, ya viene multiplicado.';
comment on column intervenciones.sistema_preventivo_id is 'Sistema preventivo que alimenta en el registro de componentes (opcional).';
comment on column intervenciones.orden is 'Orden en la pantalla.';
comment on column intervenciones.activo is 'No = ya no aparece para nuevos trabajos. Nunca se borra.';

comment on table clave_aprobacion is 'Clave de aprobación de ajustes del kardex, cifrada. Nadie la puede leer; se fija y se verifica con funciones.';
comment on column clave_aprobacion.clave_cifrada is 'Clave cifrada con bcrypt (pgcrypto).';

comment on table complejidades is 'Multiplicadores de complejidad del tiempo estándar.';
comment on column complejidades.codigo is 'leve | moderado | grave.';
comment on column complejidades.nombre is 'Nombre visible.';
comment on column complejidades.multiplicador is 'Factor que multiplica las horas estándar (ej. 0,8 / 1,0 / 1,4).';
comment on column complejidades.orden is 'Orden en la pantalla.';
comment on column complejidades.activo is 'No = no se ofrece.';

comment on table proveedores is 'Proveedores de repuestos y talleres externos (terceros).';
comment on column proveedores.nombre is 'Razón social.';
comment on column proveedores.ruc is 'RUC.';
comment on column proveedores.tipo is 'repuestos | taller_externo | ambos.';
comment on column proveedores.especialidad is 'Para talleres externos: mecanica | soldadura | ambas.';
comment on column proveedores.contacto is 'Persona de contacto.';
comment on column proveedores.telefono is 'Teléfono.';
comment on column proveedores.correo is 'Correo.';
comment on column proveedores.direccion is 'Dirección.';
comment on column proveedores.observaciones is 'Notas libres.';
comment on column proveedores.activo is 'No = ya no se usa. Nunca se borra.';

comment on table listas_valores is 'Listas editables: causas de daño, motivos de imprevisto, de no realizado y de descarte, tipos de novedad de personal y checklists de control de calidad.';
comment on column listas_valores.lista is 'causa_dano | motivo_imprevisto | motivo_no_realizado | motivo_descarte | tipo_novedad_personal | checklist_calidad | listas del kardex: motivo_llanta | kit_embrague | frenos | aceite | inyeccion | criterio | estado_compra | estado_herramienta.';
comment on column listas_valores.valor is 'Texto que se elige en la pantalla.';
comment on column listas_valores.descripcion is 'Ayuda opcional.';
comment on column listas_valores.taller is 'Solo para un taller (mecanica | soldadura); vacío = ambos.';
comment on column listas_valores.orden is 'Orden en la lista.';
comment on column listas_valores.activo is 'No = ya no se ofrece. Nunca se borra.';

-- Columnas estándar de las tablas nuevas
do $$
declare c record;
begin
  for c in select cl.relname as table_name, at.attname as column_name
             from pg_class cl join pg_namespace n on n.oid = cl.relnamespace
             join pg_attribute at on at.attrelid = cl.oid and at.attnum > 0 and not at.attisdropped
            where n.nspname = 'public' and cl.relkind = 'r'
              and at.attname in ('id','creado_en','creado_por','actualizado_en','actualizado_por','anulado','anulado_motivo','anulado_por','anulado_en')
              and col_description(cl.oid, at.attnum) is null
  loop
    execute format('comment on column %I.%I is %L', c.table_name, c.column_name, case c.column_name
      when 'id' then 'Identificador único universal (UUID).'
      when 'creado_en' then 'Fecha y hora de creación.'
      when 'creado_por' then 'Usuario que creó el registro.'
      when 'actualizado_en' then 'Fecha y hora de la última modificación.'
      when 'actualizado_por' then 'Usuario que hizo la última modificación.'
      when 'anulado' then 'Sí = registro anulado (no se borra).'
      when 'anulado_motivo' then 'Motivo de la anulación (obligatorio al anular).'
      when 'anulado_por' then 'Usuario que anuló.'
      when 'anulado_en' then 'Fecha y hora de la anulación.' end);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 008_supabase_v2.sql
set client_min_messages = warning;
-- =====================================================================
-- 008 · Ajustes de Supabase para los roles nuevos (Fase 1 unificada)
-- Igual que 005, es lo único que depende de Supabase en esta versión.
-- =====================================================================

-- Los usuarios nuevos nacen como técnico INACTIVO y sin permisos extra.
-- Solo el maestro los activa y les da rol (pantalla Maestros → Usuarios).
create or replace function public.tg_nuevo_usuario_auth() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.usuarios (id, nombre_completo, correo, rol, telefono, activo)
  values (new.id,
          coalesce(new.raw_user_meta_data->>'nombre_completo', split_part(new.email, '@', 1)),
          new.email, 'tecnico', new.raw_user_meta_data->>'telefono', false)
  on conflict (id) do nothing;
  return new;
end $$;

drop policy if exists "archivos_leer" on storage.objects;
create policy "archivos_leer" on storage.objects for select to authenticated
  using (bucket_id = 'archivos' and public.rol_actual() is not null);

drop policy if exists "archivos_subir" on storage.objects;
create policy "archivos_subir" on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos' and public.tiene_permiso('operar_ot'));

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 009_fase2_ot.sql
set client_min_messages = warning;
-- =====================================================================
-- 009 · FASE 2 · OT por segmentos + ambientes Mecánica y Soldadura
--       (cápsulas) + observaciones de técnicos.
-- Se aplica sobre 007/008. Las OT anteriores se conservan tal cual
-- (formato 'anterior'); las nuevas usan los segmentos de la sección 4.
-- =====================================================================

-- ============================================================ 1. Orden de trabajo (segmento 1)
-- Las OT que ya existían quedan como 'anterior'; las nuevas, 'segmentos'.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'ordenes_trabajo' and column_name = 'formato') then
    alter table ordenes_trabajo add column formato text not null default 'anterior';
    alter table ordenes_trabajo alter column formato set default 'segmentos';
  end if;
end $$;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_formato_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_formato_check check (formato in ('anterior','segmentos'));

alter table ordenes_trabajo alter column vehiculo_id drop not null;
alter table ordenes_trabajo alter column lectura drop not null;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_motivo_ingreso_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_motivo_ingreso_check
  check (motivo_ingreso in ('preventivo','correctivo','siniestro','llantas','fabricacion','renovado','inspeccion'));
alter table ordenes_trabajo add column if not exists combustible text;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_combustible_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_combustible_check check (combustible is null or combustible in ('E','1/4','1/2','3/4','F'));
alter table ordenes_trabajo add column if not exists fabricacion_descripcion text;
alter table ordenes_trabajo add column if not exists fabricacion_cantidad integer;
alter table ordenes_trabajo add column if not exists centro_costo_id uuid references centros_costo(id);
alter table ordenes_trabajo add column if not exists cliente_id uuid references clientes(id);
alter table ordenes_trabajo add column if not exists observaciones_recepcion text;
alter table ordenes_trabajo add column if not exists obs_supervisor_mecanica text;
alter table ordenes_trabajo add column if not exists obs_supervisor_soldadura text;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_vehiculo_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_vehiculo_check
  check (vehiculo_id is not null or motivo_ingreso = 'fabricacion');

-- Checklist de recepción de la OT
create table if not exists ot_checklist (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  item_checklist_id  uuid not null references items_checklist(id),
  resultado          text not null check (resultado in ('ok','falta','danado')),
  observacion        text,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (orden_trabajo_id, item_checklist_id)
);

-- Diagrama de daños: también desde la OT
alter table danos_vehiculo add column if not exists orden_trabajo_id uuid references ordenes_trabajo(id);
alter table danos_vehiculo drop constraint if exists danos_vehiculo_check;
alter table danos_vehiculo drop constraint if exists danos_vehiculo_origen_check;
alter table danos_vehiculo add constraint danos_vehiculo_origen_check
  check (acta_recepcion_id is not null or acta_entrega_id is not null or orden_trabajo_id is not null);

-- Fotos (Cloudflare R2): el índice vive en "archivos"
alter table archivos drop constraint if exists archivos_tipo_check;
alter table archivos add constraint archivos_tipo_check check (tipo in ('firma','proforma','foto'));

-- ============================================================ 2. Solicitud del chofer (segmento 2)
create table if not exists ot_solicitudes (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  numero_linea      integer not null,
  descripcion       text not null,
  taller_sugerido   text not null check (taller_sugerido in ('mecanica','soldadura')),
  estado            text not null default 'pendiente' check (estado in ('pendiente','atendida','no_realizada','descartada')),
  motivo            text,
  comentario        text,
  resuelto_por      uuid references usuarios(id),
  resuelto_en       timestamptz,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (estado not in ('no_realizada','descartada') or coalesce(length(trim(motivo)),0) > 0),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

-- ============================================================ 3. Hallazgos (segmento 3)
create table if not exists ot_hallazgos (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  numero_linea      integer not null,
  descripcion       text not null,
  taller            text not null check (taller in ('mecanica','soldadura')),
  sistema_id        uuid references sistemas(id),
  estado            text not null default 'pendiente' check (estado in ('pendiente','aprobado','descartado')),
  motivo            text,
  comentario        text,
  resuelto_por      uuid references usuarios(id),
  resuelto_en       timestamptz,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (estado <> 'descartado' or coalesce(length(trim(motivo)),0) > 0),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

-- ============================================================ 4. Trabajos de mecánica y soldadura (segmentos 4 y 5)
create table if not exists ot_trabajos (
  id                    uuid primary key default gen_random_uuid(),
  orden_trabajo_id      uuid not null references ordenes_trabajo(id),
  numero_linea          integer not null,
  taller                text not null check (taller in ('mecanica','soldadura')),
  sistema_id            uuid not null references sistemas(id),
  elemento_id           uuid references elementos(id),
  intervencion_id       uuid not null references intervenciones(id),
  sistema_nombre        text not null,
  elemento_nombre       text,
  intervencion_nombre   text not null,
  horas_unitarias       numeric(6,2) not null,
  cantidad              numeric(8,2) not null default 1 check (cantidad > 0),
  complejidad_id        uuid references complejidades(id),
  complejidad_nombre    text,
  multiplicador         numeric(4,2) not null default 1,
  horas_estandar        numeric(8,2) not null default 0,
  estado                text not null default 'pendiente' check (estado in ('pendiente','en_proceso','terminado','no_realizado')),
  origen                text not null check (origen in ('chofer','hallazgo','preventivo')),
  solicitud_id          uuid references ot_solicitudes(id),
  hallazgo_id           uuid references ot_hallazgos(id),
  causa                 text,
  material_base         text check (material_base in ('inoxidable','hierro_negro')),
  observacion           text,
  motivo_no_realizado   text,
  detalle_no_realizado  text,
  terminado_en          timestamptz,
  terminado_por         uuid references usuarios(id),
  anulado               boolean not null default false,
  anulado_motivo        text,
  anulado_por           uuid references usuarios(id),
  anulado_en            timestamptz,
  creado_en             timestamptz not null default now(),
  creado_por            uuid references usuarios(id),
  actualizado_en        timestamptz,
  actualizado_por       uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (estado <> 'no_realizado' or coalesce(length(trim(motivo_no_realizado)),0) > 0),
  check (origen <> 'chofer' or solicitud_id is not null),
  check (origen <> 'hallazgo' or hallazgo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists ot_trabajos_ot on ot_trabajos (orden_trabajo_id);

-- Técnicos de cada trabajo y reparto de las horas-hombre (por defecto en partes iguales)
create table if not exists ot_trabajo_tecnicos (
  id                uuid primary key default gen_random_uuid(),
  trabajo_id        uuid not null references ot_trabajos(id),
  tecnico_id        uuid not null references tecnicos(id),
  porcentaje        numeric(5,2) not null check (porcentaje > 0 and porcentaje <= 100),
  horas             numeric(8,2) not null default 0,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists ot_trabajo_tecnicos_unico on ot_trabajo_tecnicos (trabajo_id, tecnico_id) where not anulado;
create index if not exists ot_trabajo_tecnicos_tecnico on ot_trabajo_tecnicos (tecnico_id);

-- "Inspeccionado OK" por cápsula
create table if not exists ot_inspecciones (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  sistema_id        uuid not null references sistemas(id),
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists ot_inspecciones_unico on ot_inspecciones (orden_trabajo_id, sistema_id) where not anulado;

-- Imprevistos durante el trabajo (los aprueba o rechaza el supervisor)
create table if not exists ot_imprevistos (
  id                uuid primary key default gen_random_uuid(),
  orden_trabajo_id  uuid not null references ordenes_trabajo(id),
  trabajo_id        uuid not null references ot_trabajos(id),
  tecnico_id        uuid not null references tecnicos(id),
  motivo            text not null,
  detalle           text,
  minutos           integer not null check (minutos > 0 and minutos <= 1440),
  estado            text not null default 'pendiente' check (estado in ('pendiente','aprobado','rechazado')),
  resuelto_por      uuid references usuarios(id),
  resuelto_en       timestamptz,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

-- ============================================================ 5. Observaciones de técnicos (segmento 8)
alter table comentarios_ot add column if not exists tecnico_id uuid references tecnicos(id);

-- ============================================================ 6. Reglas automáticas
-- Numeración de líneas por OT
create or replace function tg_numero_linea_ot() returns trigger
language plpgsql as $$
begin
  if new.numero_linea is null or new.numero_linea = 0 then
    execute format('select coalesce(max(numero_linea), 0) + 1 from %I where orden_trabajo_id = $1', tg_table_name)
      into new.numero_linea using new.orden_trabajo_id;
  end if;
  return new;
end $$;
drop trigger if exists t3_numero on ot_solicitudes;
create trigger t3_numero before insert on ot_solicitudes for each row execute function tg_numero_linea_ot();
drop trigger if exists t3_numero on ot_hallazgos;
create trigger t3_numero before insert on ot_hallazgos for each row execute function tg_numero_linea_ot();
drop trigger if exists t3_numero on ot_trabajos;
create trigger t3_numero before insert on ot_trabajos for each row execute function tg_numero_linea_ot();

-- Solo se escribe en OT abiertas
create or replace function ot_abierta(p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from ordenes_trabajo where id = p_ot and estado <> 'entregado' and not anulado)
$$;
create or replace function tg_ot_abierta() returns trigger
language plpgsql as $$
begin
  if not ot_abierta(new.orden_trabajo_id) then
    raise exception 'La OT está cerrada o anulada: ya no se puede modificar.';
  end if;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['ot_checklist','ot_solicitudes','ot_hallazgos','ot_trabajos','ot_inspecciones','ot_imprevistos','comentarios_ot'] loop
    execute format('drop trigger if exists t4_ot_abierta on %I', t);
    execute format('create trigger t4_ot_abierta before insert or update on %I for each row execute function tg_ot_abierta()', t);
  end loop;
end $$;

-- Trabajo: copia los nombres y horas del catálogo, calcula las horas estándar y marca fechas.
create or replace function tg_ot_trabajo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades;
begin
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    new.intervencion_nombre := v_int.nombre; new.horas_unitarias := v_int.horas_estandar;
    if new.elemento_id is not null then
      select * into v_el from elementos where id = new.elemento_id;
      if v_el.sistema_id is distinct from v_sis.id then raise exception 'El elemento no pertenece a la cápsula %.', v_sis.nombre; end if;
      new.elemento_nombre := v_el.nombre;
    else
      new.elemento_nombre := null;
    end if;
  else
    select * into v_sis from sistemas where id = new.sistema_id;
  end if;
  if v_sis.aplica_complejidad then
    if new.complejidad_id is null then
      select * into v_com from complejidades where codigo = 'moderado';
      new.complejidad_id := v_com.id;
    end if;
    if tg_op = 'INSERT' or new.complejidad_id is distinct from old.complejidad_id then
      select * into v_com from complejidades where id = new.complejidad_id;
      new.complejidad_nombre := v_com.nombre; new.multiplicador := coalesce(v_com.multiplicador, 1);
    end if;
  else
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  end if;
  new.horas_estandar := round(new.horas_unitarias * new.cantidad * new.multiplicador, 2);
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  return new;
end $$;
drop trigger if exists t3_trabajo on ot_trabajos;
create trigger t3_trabajo before insert or update on ot_trabajos for each row execute function tg_ot_trabajo();

-- Reparto: horas de cada técnico = horas estándar del trabajo × porcentaje.
create or replace function tg_ot_trabajo_tecnico() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.horas := round((select horas_estandar from ot_trabajos where id = new.trabajo_id) * new.porcentaje / 100, 2);
  return new;
end $$;
drop trigger if exists t3_reparto on ot_trabajo_tecnicos;
create trigger t3_reparto before insert or update on ot_trabajo_tecnicos for each row execute function tg_ot_trabajo_tecnico();

create or replace function tg_ot_trabajo_recalcular() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.horas_estandar is distinct from old.horas_estandar then
    update ot_trabajo_tecnicos set horas = round(new.horas_estandar * porcentaje / 100, 2)
     where trabajo_id = new.id and not anulado;
  end if;
  return null;
end $$;
drop trigger if exists t8_recalcular on ot_trabajos;
create trigger t8_recalcular after update on ot_trabajos for each row execute function tg_ot_trabajo_recalcular();

-- Imprevisto: registra quién y cuándo lo resolvió
create or replace function tg_ot_resolucion() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.estado is distinct from old.estado then
    if new.estado in ('pendiente') then new.resuelto_por := null; new.resuelto_en := null;
    else new.resuelto_por := usuario_actual(); new.resuelto_en := now(); end if;
  end if;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['ot_imprevistos','ot_solicitudes','ot_hallazgos'] loop
    execute format('drop trigger if exists t5_resolucion on %I', t);
    execute format('create trigger t5_resolucion before update on %I for each row execute function tg_ot_resolucion()', t);
  end loop;
end $$;

-- Observación del técnico: el código del técnico se pone solo y no se edita.
create or replace function tg_observacion_tecnico() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.tecnico_id := tecnico_actual();
    new.usuario_id := usuario_actual();
    new.fecha_hora := now();
  elsif new.texto is distinct from old.texto or new.tecnico_id is distinct from old.tecnico_id then
    raise exception 'Las observaciones no se editan: agregue otra observación.';
  end if;
  return new;
end $$;
drop trigger if exists t3_observacion on comentarios_ot;
create trigger t3_observacion before insert or update on comentarios_ot for each row execute function tg_observacion_tecnico();

-- ¿El técnico que opera está asignado a la OT?
create or replace function asignado_a_ot(p_ot uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from ot_trabajo_tecnicos tt join ot_trabajos t on t.id = tt.trabajo_id
                  where t.orden_trabajo_id = p_ot and not t.anulado and not tt.anulado and tt.tecnico_id = tecnico_actual())
      or exists (select 1 from lineas_trabajo l where l.orden_trabajo_id = p_ot and not l.anulado and l.tecnico_id = tecnico_actual())
$$;

-- ============================================================ 7. Funciones de negocio
-- Abre la OT (segmento 1) con checklist, daños y la solicitud del chofer (segmento 2).
-- Idempotente por id_local.
create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text; v_tipo text := coalesce(p->>'motivo_ingreso','correctivo');
        v_item jsonb; v_dano jsonb; v_sol jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  if nullif(p->>'vehiculo_id','') is not null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if not found then raise exception 'Vehículo no encontrado.'; end if;
    if p->>'lectura' is null then raise exception 'Falta el kilometraje (u horómetro) de ingreso.'; end if;
    if (p->>'lectura')::numeric < v_veh.lectura_actual then
      raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
    end if;
    select numero into v_abierta from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
    if v_abierta is not null then
      raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
    end if;
  elsif v_tipo <> 'fabricacion' then
    raise exception 'Elija el vehículo. Solo una OT de fabricación para stock puede ir sin vehículo.';
  end if;
  if v_tipo = 'fabricacion' and coalesce(trim(p->>'fabricacion_descripcion'), '') = '' and v_veh.id is null then
    raise exception 'Describa qué se fabrica (ej. 5 portallantas).';
  end if;

  insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura, combustible, fabricacion_descripcion, fabricacion_cantidad,
         centro_costo_id, cliente_id, observaciones_recepcion)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, 'segmentos', v_veh.id, nullif(p->>'conductor_id','')::uuid,
          (p->>'lectura')::numeric, v_tipo, p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'supervisor' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()), nullif(p->>'combustible',''),
          nullif(p->>'fabricacion_descripcion',''), nullif(p->>'fabricacion_cantidad','')::int,
          v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end, nullif(p->>'observaciones','') )
  returning * into v_ot;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if v_item->>'resultado' is not null then
      insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
      values (v_ot.id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, v_ot.id, (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  for v_sol in select * from jsonb_array_elements(coalesce(p->'solicitudes','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      n := n + 1;
      insert into ot_solicitudes (orden_trabajo_id, numero_linea, descripcion, taller_sugerido)
      values (v_ot.id, n, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller_sugerido','mecanica'));
    end if;
  end loop;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  if v_veh.id is not null then
    update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura,
           conductor_asignado_id = coalesce(conductor_asignado_id, v_ot.conductor_id)
     where id = v_veh.id and lectura_actual <= v_ot.lectura;
  end if;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

-- Agrega o edita un trabajo con sus técnicos y el reparto de horas (todo junto).
-- p: { id?, orden_trabajo_id, intervencion_id, elemento_id, cantidad, complejidad_id, origen,
--      solicitud_id?, hallazgo_id?, hallazgo_nuevo?: {descripcion}, causa, material_base, observacion,
--      tecnicos: [{tecnico_id, porcentaje?}] }   (sin porcentaje = partes iguales)
create or replace function guardar_trabajo(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_id uuid := nullif(p->>'id','')::uuid; v_t ot_trabajos; v_ot uuid; v_hall uuid := nullif(p->>'hallazgo_id','')::uuid;
        v_tec jsonb; v_n int; v_suma numeric := 0; v_pct numeric; v_ids uuid[] := '{}'; v_taller text; v_esp text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor registra trabajos.'; end if;
  if v_id is not null then
    select * into v_t from ot_trabajos where id = v_id;
    if not found or v_t.anulado then raise exception 'Trabajo no encontrado.'; end if;
    v_ot := v_t.orden_trabajo_id;
  else
    v_ot := (p->>'orden_trabajo_id')::uuid;
  end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se puede modificar.'; end if;
  select s.taller into v_taller from intervenciones i join sistemas s on s.id = i.sistema_id
   where i.id = coalesce(nullif(p->>'intervencion_id','')::uuid, v_t.intervencion_id);

  -- Origen
  if p ? 'origen' and p->>'origen' = 'hallazgo' and v_hall is null and coalesce(trim(p#>>'{hallazgo_nuevo,descripcion}'),'') <> '' then
    insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, sistema_id, estado, resuelto_por, resuelto_en)
    values (v_ot, trim(p#>>'{hallazgo_nuevo,descripcion}'), v_taller,
            (select sistema_id from intervenciones where id = (p->>'intervencion_id')::uuid), 'aprobado', usuario_actual(), now())
    returning id into v_hall;
  elsif v_hall is not null then
    update ot_hallazgos set estado = 'aprobado' where id = v_hall and orden_trabajo_id = v_ot and estado = 'pendiente';
    if not exists (select 1 from ot_hallazgos where id = v_hall and orden_trabajo_id = v_ot and estado = 'aprobado') then
      raise exception 'El hallazgo elegido fue descartado o no es de esta OT.';
    end if;
  end if;
  if nullif(p->>'solicitud_id','') is not null and not exists (
       select 1 from ot_solicitudes where id = (p->>'solicitud_id')::uuid and orden_trabajo_id = v_ot and not anulado and estado in ('pendiente','atendida')) then
    raise exception 'La línea de la solicitud del chofer ya se cerró como no realizada o descartada.';
  end if;

  if v_id is null then
    insert into ot_trabajos (orden_trabajo_id, numero_linea, taller, sistema_id, elemento_id, intervencion_id, sistema_nombre, intervencion_nombre,
           horas_unitarias, cantidad, complejidad_id, origen, solicitud_id, hallazgo_id, causa, material_base, observacion)
    values (v_ot, 0, 'mecanica', (select sistema_id from intervenciones where id = (p->>'intervencion_id')::uuid),
            nullif(p->>'elemento_id','')::uuid, (p->>'intervencion_id')::uuid, '', '', 0,
            coalesce((p->>'cantidad')::numeric, 1), nullif(p->>'complejidad_id','')::uuid, p->>'origen',
            case when p->>'origen' = 'chofer' then nullif(p->>'solicitud_id','')::uuid end,
            case when p->>'origen' = 'hallazgo' then v_hall end,
            nullif(p->>'causa',''), nullif(p->>'material_base',''), nullif(p->>'observacion',''))
    returning * into v_t;
  else
    update ot_trabajos set
      cantidad = coalesce((p->>'cantidad')::numeric, cantidad),
      complejidad_id = case when p ? 'complejidad_id' then nullif(p->>'complejidad_id','')::uuid else complejidad_id end,
      elemento_id = case when p ? 'elemento_id' then nullif(p->>'elemento_id','')::uuid else elemento_id end,
      origen = coalesce(p->>'origen', origen),
      solicitud_id = case when coalesce(p->>'origen', origen) = 'chofer' then coalesce(nullif(p->>'solicitud_id','')::uuid, solicitud_id) end,
      hallazgo_id = case when coalesce(p->>'origen', origen) = 'hallazgo' then coalesce(v_hall, hallazgo_id) end,
      causa = case when p ? 'causa' then nullif(p->>'causa','') else causa end,
      material_base = case when p ? 'material_base' then nullif(p->>'material_base','') else material_base end,
      observacion = case when p ? 'observacion' then nullif(p->>'observacion','') else observacion end
    where id = v_id returning * into v_t;
  end if;
  if v_t.solicitud_id is not null then
    update ot_solicitudes set estado = 'atendida' where id = v_t.solicitud_id and estado = 'pendiente';
  end if;

  -- Técnicos y reparto
  if p ? 'tecnicos' then
    v_n := jsonb_array_length(p->'tecnicos');
    if v_n = 0 then raise exception 'Asigne al menos un técnico.'; end if;
    for v_tec in select * from jsonb_array_elements(p->'tecnicos') loop
      v_pct := coalesce(nullif(v_tec->>'porcentaje','')::numeric, round(100.0 / v_n, 2));
      v_suma := v_suma + v_pct;
      select especialidad into v_esp from tecnicos where id = (v_tec->>'tecnico_id')::uuid and activo;
      if v_esp is null then raise exception 'Uno de los técnicos no existe o está inactivo.'; end if;
      v_ids := v_ids || (v_tec->>'tecnico_id')::uuid;
    end loop;
    if (p->'tecnicos'->0 ? 'porcentaje') and abs(v_suma - 100) > 0.05 then
      raise exception 'El reparto de horas debe sumar 100 %% (suma %).', v_suma;
    end if;
    update ot_trabajo_tecnicos set anulado = true, anulado_motivo = 'Cambio de técnicos o de reparto'
     where trabajo_id = v_t.id and not anulado;
    for v_tec in select * from jsonb_array_elements(p->'tecnicos') loop
      insert into ot_trabajo_tecnicos (trabajo_id, tecnico_id, porcentaje)
      values (v_t.id, (v_tec->>'tecnico_id')::uuid, coalesce(nullif(v_tec->>'porcentaje','')::numeric, round(100.0 / v_n, 2)));
    end loop;
    -- el redondeo de partes iguales (33,33 × 3) se ajusta en el primero
    if not (p->'tecnicos'->0 ? 'porcentaje') then
      update ot_trabajo_tecnicos set porcentaje = porcentaje + (100 - (select sum(porcentaje) from ot_trabajo_tecnicos where trabajo_id = v_t.id and not anulado))
       where id = (select id from ot_trabajo_tecnicos where trabajo_id = v_t.id and not anulado order by creado_en, id limit 1);
    end if;
  elsif v_id is null then
    raise exception 'Asigne al menos un técnico.';
  end if;
  return jsonb_build_object('trabajo_id', v_t.id, 'numero_linea', v_t.numero_linea, 'horas_estandar', v_t.horas_estandar);
end $$;

-- Cambio de estado de la OT. Al cerrar ("entregado"): sin trabajos pendientes o en proceso
-- y sin líneas del segmento 2 sin resolver. (Control de calidad y acta de entrega: Fase 4.)
create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text default null)
returns void language plpgsql set search_path = public as $$
declare v_ot ordenes_trabajo;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor puede cambiar el estado de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if v_ot.formato = 'segmentos' then
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos pendientes o en proceso. Márquelos como terminados o no realizados antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente') then
      raise exception 'Hay líneas de la solicitud del chofer sin resolver (atendida, no realizada o descartada).';
    end if;
    if p_estado = 'entregado' and not exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado)
       and not exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado) then
      raise exception 'La OT no tiene trabajos ni inspecciones. Registre al menos uno o anule la OT.';
    end if;
  else
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
      raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = case when formato = 'segmentos'
         then (select coalesce(sum(horas_estandar),0) from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado = 'terminado')
         else (select coalesce(sum(h.horas),0) from registros_horas h join lineas_trabajo l on l.id = h.linea_trabajo_id
                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado) end
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $$;

-- ============================================================ 8. Vistas
create or replace view v_ot_lista with (security_invoker = true) as
select o.id, o.numero, o.formato, o.estado, o.motivo_ingreso, o.prioridad, o.inmovilizado, o.fecha_apertura, o.fecha_cierre,
       o.lectura, o.anulado, o.fabricacion_descripcion, o.fabricacion_cantidad, o.falla_reportada,
       v.id as vehiculo_id, v.codigo, v.placa, t.nombre as tipo_vehiculo, t.unidad_medida, v.propiedad,
       c.nombre as cliente, cc.codigo as centro_costo,
       round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1) as horas_parado_actual,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.taller = 'mecanica') as trabajos_mecanica,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.taller = 'soldadura') as trabajos_soldadura,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado = 'terminado') as trabajos_terminados,
       (select count(*) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado in ('pendiente','en_proceso')) as trabajos_abiertos,
       (select coalesce(sum(x.horas_estandar),0) from ot_trabajos x where x.orden_trabajo_id = o.id and not x.anulado and x.estado <> 'no_realizado') as horas_estandar,
       (select count(*) from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado and s.estado = 'pendiente') as solicitudes_pendientes,
       (select count(*) from ot_hallazgos h where h.orden_trabajo_id = o.id and not h.anulado and h.estado = 'pendiente') as hallazgos_pendientes,
       (select count(*) from ot_imprevistos i where i.orden_trabajo_id = o.id and not i.anulado and i.estado = 'pendiente') as imprevistos_pendientes
  from ordenes_trabajo o
  left join vehiculos v on v.id = o.vehiculo_id
  left join tipos_vehiculo t on t.id = v.tipo_vehiculo_id
  left join clientes c on c.id = o.cliente_id
  left join centros_costo cc on cc.id = o.centro_costo_id;

create or replace view v_ot_trabajos with (security_invoker = true) as
select t.*,
       coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', tt.tecnico_id, 'codigo', te.codigo, 'nombre', te.nombres,
                                                     'porcentaje', tt.porcentaje, 'horas', tt.horas) order by te.codigo)
                   from ot_trabajo_tecnicos tt join tecnicos te on te.id = tt.tecnico_id
                  where tt.trabajo_id = t.id and not tt.anulado), '[]'::jsonb) as tecnicos,
       s.numero_linea as solicitud_linea, s.descripcion as solicitud_descripcion,
       h.numero_linea as hallazgo_linea, h.descripcion as hallazgo_descripcion
  from ot_trabajos t
  left join ot_solicitudes s on s.id = t.solicitud_id
  left join ot_hallazgos h on h.id = t.hallazgo_id;

-- Trabajos asignados al técnico que opera (portal del técnico).
create or replace view v_mis_trabajos with (security_invoker = true) as
select t.id, t.orden_trabajo_id, o.numero, o.estado as estado_ot, v.codigo, v.placa, o.motivo_ingreso, o.prioridad,
       t.taller, t.sistema_nombre, t.elemento_nombre, t.intervencion_nombre, t.cantidad, t.estado, t.observacion,
       tt.porcentaje, tt.horas, t.creado_en
  from ot_trabajo_tecnicos tt
  join ot_trabajos t on t.id = tt.trabajo_id
  join ordenes_trabajo o on o.id = t.orden_trabajo_id
  left join vehiculos v on v.id = o.vehiculo_id
 where not tt.anulado and not t.anulado and not o.anulado and tt.tecnico_id = tecnico_actual();

-- Observaciones de técnicos con su código
create or replace view v_observaciones_ot with (security_invoker = true) as
select c.id, c.orden_trabajo_id, c.fecha_hora, c.texto, c.anulado, te.codigo as tecnico_codigo, te.nombres as tecnico_nombre,
       u.nombre_completo as usuario
  from comentarios_ot c
  left join tecnicos te on te.id = c.tecnico_id
  left join usuarios u on u.id = c.usuario_id;

-- ============================================================ 9. Reglas comunes y permisos
do $$ begin perform aplicar_reglas_comunes(); end $$;

do $$
declare t text;
begin
  foreach t in array array['ot_checklist','ot_solicitudes','ot_hallazgos','ot_trabajos','ot_trabajo_tecnicos','ot_inspecciones','ot_imprevistos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
    execute format($p$create policy leer on %I for select to authenticated using (rol_actual() is not null)$p$, t);
    execute format($p$create policy crear on %I for insert to authenticated with check (tiene_permiso('operar_ot'))$p$, t);
    execute format($p$create policy modificar on %I for update to authenticated using (tiene_permiso('operar_ot'))$p$, t);
  end loop;
end $$;

-- Segmento 8: solo los técnicos asignados a la OT escriben; nadie edita (se anula con motivo, solo el supervisor).
drop policy if exists crear on comentarios_ot;
create policy crear on comentarios_ot for insert to authenticated with check (tecnico_actual() is not null and asignado_a_ot(orden_trabajo_id));
drop policy if exists modificar on comentarios_ot;
create policy modificar on comentarios_ot for update to authenticated using (tiene_permiso('operar_ot'));

grant select on v_ot_lista, v_ot_trabajos, v_mis_trabajos, v_observaciones_ot to authenticated;
grant execute on function guardar_trabajo(jsonb), ot_abierta(uuid), asignado_a_ot(uuid) to authenticated;
revoke execute on function guardar_trabajo(jsonb), abrir_ot(jsonb), cambiar_estado_ot(uuid,text,text) from public, anon;
grant execute on function abrir_ot(jsonb), cambiar_estado_ot(uuid,text,text) to authenticated;
revoke all on all tables in schema public from anon;

-- ============================================================ 10. Diccionario de datos
comment on column ordenes_trabajo.formato is 'anterior (OT de la versión anterior, con lineas_trabajo) | segmentos (OT por segmentos de la especificación unificada).';
comment on column ordenes_trabajo.motivo_ingreso is 'Tipo de OT: preventivo | correctivo | siniestro (golpe/siniestro) | llantas | fabricacion | renovado | inspeccion.';
comment on column ordenes_trabajo.vehiculo_id is 'Vehículo. Puede ir vacío solo en fabricación para stock.';
comment on column ordenes_trabajo.lectura is 'Km u horómetro al ingresar (vacío en fabricación para stock).';
comment on column ordenes_trabajo.combustible is 'Combustible al ingresar: E / 1/4 / 1/2 / 3/4 / F.';
comment on column ordenes_trabajo.fabricacion_descripcion is 'Fabricación para stock: qué se fabrica (ej. portallantas).';
comment on column ordenes_trabajo.fabricacion_cantidad is 'Fabricación para stock: cuántas unidades.';
comment on column ordenes_trabajo.centro_costo_id is 'Centro de costo del vehículo al abrir la OT (las rentadas van a MNTOPL3RAS).';
comment on column ordenes_trabajo.cliente_id is 'Cliente, si la unidad es rentada (para el reporte por cliente).';
comment on column ordenes_trabajo.observaciones_recepcion is 'Observaciones generales de la recepción (segmento 1).';
comment on column ordenes_trabajo.obs_supervisor_mecanica is 'Observación del supervisor en el segmento 4 (trabajos de mecánica).';
comment on column ordenes_trabajo.obs_supervisor_soldadura is 'Observación del supervisor en el segmento 5 (trabajos de soldadura).';

comment on table ot_checklist is 'Checklist de recepción de la OT (segmento 1).';
comment on column ot_checklist.orden_trabajo_id is 'OT.';
comment on column ot_checklist.item_checklist_id is 'Ítem del checklist de recepción (Maestros).';
comment on column ot_checklist.resultado is 'ok | falta | danado.';
comment on column ot_checklist.observacion is 'Detalle si falta o está dañado.';
comment on column danos_vehiculo.orden_trabajo_id is 'OT en la que se marcó el daño (recepción).';

comment on table ot_solicitudes is 'Segmento 2: lo que reporta el chofer. Cada línea termina atendida, no realizada o descartada.';
comment on column ot_solicitudes.orden_trabajo_id is 'OT.';
comment on column ot_solicitudes.numero_linea is 'Número de línea dentro de la OT.';
comment on column ot_solicitudes.descripcion is 'Lo que reporta el chofer.';
comment on column ot_solicitudes.taller_sugerido is 'mecanica | soldadura.';
comment on column ot_solicitudes.estado is 'pendiente | atendida (se convirtió en trabajos) | no_realizada | descartada.';
comment on column ot_solicitudes.motivo is 'Motivo obligatorio si no se realizó o se descartó (de las listas de Maestros).';
comment on column ot_solicitudes.comentario is 'Comentario libre.';
comment on column ot_solicitudes.resuelto_por is 'Quién la cerró.';
comment on column ot_solicitudes.resuelto_en is 'Cuándo se cerró.';

comment on table ot_hallazgos is 'Segmento 3: trabajos que se encontraron en la revisión y que el chofer no reportó. Los registra el supervisor.';
comment on column ot_hallazgos.orden_trabajo_id is 'OT.';
comment on column ot_hallazgos.numero_linea is 'Número de línea dentro de la OT.';
comment on column ot_hallazgos.descripcion is 'Qué se encontró.';
comment on column ot_hallazgos.taller is 'mecanica | soldadura.';
comment on column ot_hallazgos.sistema_id is 'Cápsula relacionada (opcional).';
comment on column ot_hallazgos.estado is 'pendiente | aprobado (pasa a trabajo con origen hallazgo) | descartado.';
comment on column ot_hallazgos.motivo is 'Motivo obligatorio si se descarta.';
comment on column ot_hallazgos.comentario is 'Comentario libre.';
comment on column ot_hallazgos.resuelto_por is 'Quién lo aprobó o descartó.';
comment on column ot_hallazgos.resuelto_en is 'Cuándo.';

comment on table ot_trabajos is 'Segmentos 4 (mecánica) y 5 (soldadura): cada trabajo registrado desde las cápsulas del ambiente.';
comment on column ot_trabajos.orden_trabajo_id is 'OT.';
comment on column ot_trabajos.numero_linea is 'Número de línea dentro de la OT.';
comment on column ot_trabajos.taller is 'mecanica (segmento 4) | soldadura (segmento 5). Sale de la cápsula.';
comment on column ot_trabajos.sistema_id is 'Cápsula (sistema o componente).';
comment on column ot_trabajos.elemento_id is 'Elemento atendido.';
comment on column ot_trabajos.intervencion_id is 'Intervención del catálogo.';
comment on column ot_trabajos.sistema_nombre is 'Nombre de la cápsula al momento de registrar (no cambia si el catálogo cambia).';
comment on column ot_trabajos.elemento_nombre is 'Nombre del elemento al momento de registrar.';
comment on column ot_trabajos.intervencion_nombre is 'Nombre de la intervención al momento de registrar.';
comment on column ot_trabajos.horas_unitarias is 'Horas estándar del catálogo al momento de registrar.';
comment on column ot_trabajos.cantidad is 'Cantidad de unidades intervenidas.';
comment on column ot_trabajos.complejidad_id is 'Complejidad (si la cápsula aplica complejidad).';
comment on column ot_trabajos.complejidad_nombre is 'Nombre de la complejidad al registrar.';
comment on column ot_trabajos.multiplicador is 'Multiplicador de complejidad usado (1 si no aplica).';
comment on column ot_trabajos.horas_estandar is 'Horas-hombre totales = horas unitarias × cantidad × multiplicador.';
comment on column ot_trabajos.estado is 'pendiente | en_proceso | terminado | no_realizado. Lo cambia el supervisor.';
comment on column ot_trabajos.origen is 'chofer (solicitud) | hallazgo | preventivo.';
comment on column ot_trabajos.solicitud_id is 'Línea de la solicitud del chofer que atiende.';
comment on column ot_trabajos.hallazgo_id is 'Hallazgo del que sale.';
comment on column ot_trabajos.causa is 'Causa del daño (lista de Maestros).';
comment on column ot_trabajos.material_base is 'Soldadura: inoxidable | hierro_negro.';
comment on column ot_trabajos.observacion is 'Observación del registro del trabajo.';
comment on column ot_trabajos.motivo_no_realizado is 'Motivo obligatorio si el trabajo no se realizó (queda pendiente de la unidad).';
comment on column ot_trabajos.detalle_no_realizado is 'Detalle libre del no realizado.';
comment on column ot_trabajos.terminado_en is 'Cuándo se marcó terminado.';
comment on column ot_trabajos.terminado_por is 'Quién lo marcó terminado (supervisor).';

comment on table ot_trabajo_tecnicos is 'Técnicos de cada trabajo y reparto de las horas-hombre (por defecto en partes iguales).';
comment on column ot_trabajo_tecnicos.trabajo_id is 'Trabajo.';
comment on column ot_trabajo_tecnicos.tecnico_id is 'Técnico.';
comment on column ot_trabajo_tecnicos.porcentaje is 'Parte de las horas que le corresponde (los del trabajo suman 100).';
comment on column ot_trabajo_tecnicos.horas is 'Horas estándar que se le acreditan = horas del trabajo × porcentaje.';

comment on table ot_inspecciones is '“Inspeccionado OK” de cada cápsula en la OT: se revisó sin novedades.';
comment on column ot_inspecciones.orden_trabajo_id is 'OT.';
comment on column ot_inspecciones.sistema_id is 'Cápsula inspeccionada.';

comment on table ot_imprevistos is 'Imprevistos durante el trabajo. Los aprobados no le restan producción al técnico.';
comment on column ot_imprevistos.orden_trabajo_id is 'OT.';
comment on column ot_imprevistos.trabajo_id is 'Trabajo afectado.';
comment on column ot_imprevistos.tecnico_id is 'Técnico afectado.';
comment on column ot_imprevistos.motivo is 'Motivo (lista de Maestros).';
comment on column ot_imprevistos.detalle is 'Texto libre.';
comment on column ot_imprevistos.minutos is 'Minutos de afectación.';
comment on column ot_imprevistos.estado is 'pendiente | aprobado | rechazado (lo decide el supervisor).';
comment on column ot_imprevistos.resuelto_por is 'Quién lo aprobó o rechazó.';
comment on column ot_imprevistos.resuelto_en is 'Cuándo.';

comment on table comentarios_ot is 'Segmento 8: observaciones de los técnicos asignados a la OT. No se editan ni se borran.';
comment on column comentarios_ot.tecnico_id is 'Técnico que escribió (se pone solo con su código).';

do $$
declare c record;
begin
  for c in select cl.relname as table_name, at.attname as column_name
             from pg_class cl join pg_namespace n on n.oid = cl.relnamespace
             join pg_attribute at on at.attrelid = cl.oid and at.attnum > 0 and not at.attisdropped
            where n.nspname = 'public' and cl.relkind = 'r'
              and at.attname in ('id','creado_en','creado_por','actualizado_en','actualizado_por','anulado','anulado_motivo','anulado_por','anulado_en')
              and col_description(cl.oid, at.attnum) is null
  loop
    execute format('comment on column %I.%I is %L', c.table_name, c.column_name, case c.column_name
      when 'id' then 'Identificador único universal (UUID).'
      when 'creado_en' then 'Fecha y hora de creación.'
      when 'creado_por' then 'Usuario que creó el registro.'
      when 'actualizado_en' then 'Fecha y hora de la última modificación.'
      when 'actualizado_por' then 'Usuario que hizo la última modificación.'
      when 'anulado' then 'Sí = registro anulado (no se borra).'
      when 'anulado_motivo' then 'Motivo de la anulación (obligatorio al anular).'
      when 'anulado_por' then 'Usuario que anuló.'
      when 'anulado_en' then 'Fecha y hora de la anulación.' end);
  end loop;
end $$;

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 010_tempario_mecanica.sql
set client_min_messages = warning;
-- =====================================================================
-- 010 · Tempario de mecánica y eléctricos definido con los técnicos
--       (referencias/tempario_mecanica_electricos.xlsx).
-- * Las intervenciones pueden tener código, grupo (sub-categoría dentro
--   de la cápsula) y una nota (ej. duración total estimada).
-- * Las horas estándar pasan a 3 decimales (5 min = 0,083 h).
-- * Carga el tempario en las cápsulas de mecánica. Solo agrega lo que no
--   existe: se puede ejecutar más de una vez y no pisa cambios hechos en Maestros.
-- Conversión usada: tiempos en horas tal cual; "1 persona N días" = N × 8 horas-hombre.
-- =====================================================================

-- Las vistas dependen de las columnas que cambian de tipo: se recrean.
drop view if exists v_catalogo_trabajos;
drop view if exists v_mis_trabajos;
drop view if exists v_ot_trabajos;

alter table intervenciones alter column horas_estandar type numeric(7,3);
alter table ot_trabajos alter column horas_unitarias type numeric(7,3);
alter table intervenciones add column if not exists codigo text;
alter table intervenciones add column if not exists grupo text;
alter table intervenciones add column if not exists nota text;

comment on column intervenciones.horas_estandar is 'Horas-hombre totales del trabajo (3 decimales: 5 min = 0,083 h). Si exige dos personas, ya viene multiplicado.';
comment on column intervenciones.codigo is 'Código del trabajo en el tempario (opcional).';
comment on column intervenciones.grupo is 'Sub-categoría dentro de la cápsula (ej. Checklist, Eléctricos puntuales, Electrónicos). Ordena y agrupa la lista.';
comment on column intervenciones.nota is 'Nota visible al elegir el trabajo (ej. duración total estimada con esperas).';
comment on column ot_trabajos.horas_unitarias is 'Horas estándar del catálogo al momento de registrar (3 decimales).';

create view v_catalogo_trabajos with (security_invoker = true) as
select s.taller, s.id as sistema_id, s.nombre as sistema, s.orden as sistema_orden, s.activo as sistema_activo,
       s.aplica_complejidad,
       (select count(*) from elementos e where e.sistema_id = s.id and e.activo) as elementos_activos,
       i.id as intervencion_id, i.nombre as intervencion, i.horas_estandar,
       i.orden as intervencion_orden, i.activo as intervencion_activo,
       p.codigo as sistema_preventivo, p.nombre as sistema_preventivo_nombre,
       i.grupo, i.codigo, i.nota
  from sistemas s
  left join intervenciones i on i.sistema_id = s.id
  left join sistemas_preventivos p on p.id = i.sistema_preventivo_id;

create view v_ot_trabajos with (security_invoker = true) as
select t.*,
       coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', tt.tecnico_id, 'codigo', te.codigo, 'nombre', te.nombres,
                                                     'porcentaje', tt.porcentaje, 'horas', tt.horas) order by te.codigo)
                   from ot_trabajo_tecnicos tt join tecnicos te on te.id = tt.tecnico_id
                  where tt.trabajo_id = t.id and not tt.anulado), '[]'::jsonb) as tecnicos,
       s.numero_linea as solicitud_linea, s.descripcion as solicitud_descripcion,
       h.numero_linea as hallazgo_linea, h.descripcion as hallazgo_descripcion
  from ot_trabajos t
  left join ot_solicitudes s on s.id = t.solicitud_id
  left join ot_hallazgos h on h.id = t.hallazgo_id;

create view v_mis_trabajos with (security_invoker = true) as
select t.id, t.orden_trabajo_id, o.numero, o.estado as estado_ot, v.codigo, v.placa, o.motivo_ingreso, o.prioridad,
       t.taller, t.sistema_nombre, t.elemento_nombre, t.intervencion_nombre, t.cantidad, t.estado, t.observacion,
       tt.porcentaje, tt.horas, t.creado_en
  from ot_trabajo_tecnicos tt
  join ot_trabajos t on t.id = tt.trabajo_id
  join ordenes_trabajo o on o.id = t.orden_trabajo_id
  left join vehiculos v on v.id = o.vehiculo_id
 where not tt.anulado and not t.anulado and not o.anulado and tt.tecnico_id = tecnico_actual();

grant select on v_catalogo_trabajos, v_ot_trabajos, v_mis_trabajos to authenticated;
revoke all on v_catalogo_trabajos, v_ot_trabajos, v_mis_trabajos from anon;

-- Tempario: cápsula, intervención, horas, grupo, código, nota, sistema preventivo, orden
insert into intervenciones (sistema_id, nombre, horas_estandar, grupo, codigo, nota, sistema_preventivo_id, orden)
select s.id, x.nombre, x.horas, x.grupo, x.codigo, x.nota, (select id from sistemas_preventivos where codigo = x.prev), x.orden
from (values
 ('Sistema eléctrico','SACAR BATERIA',0.5,'Checklist',null,null,null,1),
 ('Sistema eléctrico','REVISION DE LUCES DE UNIDAD (POST|DEL|LAT|INT)',0.0833,'Checklist',null,null,null,2),
 ('Sistema eléctrico','REVISION DE PLUMAS',0.0833,'Checklist',null,null,null,3),
 ('Sistema eléctrico','ESCANEO DE UNIDAD',0.25,'Checklist',null,null,null,4),
 ('Sistema eléctrico','REPARACION DE MOTOR DE ARRANQUE',1.0,'Eléctricos puntuales',null,null,null,5),
 ('Sistema eléctrico','CAMBIO FARO RH|LH',0.5,'Eléctricos puntuales',null,null,null,6),
 ('Sistema eléctrico','CAMBIO DE LUCES DE RUTA',0.1667,'Eléctricos puntuales',null,null,null,7),
 ('Sistema eléctrico','CAMBIO DE HALOGENO DE RETRO',0.3333,'Eléctricos puntuales',null,null,null,8),
 ('Sistema eléctrico','CAMBIO DE PITO DE RETRO',0.25,'Eléctricos puntuales',null,null,null,9),
 ('Sistema eléctrico','CAMBIO DE ALTERNADOR',0.75,'Eléctricos puntuales',null,null,null,10),
 ('Sistema eléctrico','TRABAJO ADICIONAL DE TECNICO',0.5,'Eléctricos puntuales',null,null,null,11),
 ('Sistema eléctrico','REPARACION DE MOTOR ELEVAVIDRIO',1.0,'Eléctricos puntuales',null,'Duración total estimada: 6 horas',null,12),
 ('Sistema eléctrico','REPARACION DE MECANISMO ELEVAVIDRIO',1.0,'Eléctricos puntuales',null,'Duración total estimada: 6 horas',null,13),
 ('Sistema eléctrico','REPARACION DE MECANISMO LIMPIAVIDRIOS',1.0,'Eléctricos puntuales',null,'Duración total estimada: 4 horas',null,14),
 ('Sistema eléctrico','REPARACION DE FRENO DE ESCAPE',1.0,'Eléctricos puntuales',null,'Duración total estimada: 2.5 horas',null,15),
 ('Sistema eléctrico','REVISION DE ENCENDIDO DE UNIDAD',1.0,'Electrónicos',null,'Duración total estimada: 1 hora',null,16),
 ('Sistema eléctrico','REVISION DE FUSILERA',1.0,'Electrónicos',null,'Duración total estimada: 1 hora',null,17),
 ('Sistema eléctrico','REVISION DE LINEA',0.75,'Electrónicos',null,'Duración total estimada: 4 dias peor escenario',null,18),
 ('Sistema eléctrico','DESMONTAJE DE TABLERO DE CABINA',4.0,'Electrónicos',null,null,null,19),
 ('Sistema eléctrico','REPARACION DE ECU',1.0,'Electrónicos',null,'Duración total estimada: 2 a 3 dias',null,20),
 ('Sistema eléctrico','DIAGNOSTICO DE ECU',1.0,'Electrónicos',null,'Duración total estimada: 2 horas',null,21),
 ('Motor','REVISION DE MOTOR POR NO ENCENDIDO',2.0,null,'01141',null,null,1),
 ('Motor','REVISION DE MOTOR POR PERDIDA DE POTENCIA',2.0,null,'00160',null,null,2),
 ('Motor','REVISION DE TESTIGO DE TABLERO ENCENDIDO',1.0,null,'00059',null,null,3),
 ('Motor','DIAGNOSTICO DE DAÑO DE MOTOR',2.0,null,'00635',null,null,4),
 ('Motor','DESARME DE MOTOR COMPLETO',16,null,null,'Referencia de los técnicos: entre 1 persona 2 día entre 2 1 días',null,5),
 ('Motor','DESARME DE MOTOR 3/4',8,null,null,'Referencia de los técnicos: 1 persona 1 día',null,6),
 ('Motor','ARMADO DE MOTOR COMPLETO',32,null,null,'Referencia de los técnicos: entre 1 persona 4 días',null,7),
 ('Motor','ARMADO DE MOTOR 3/4',8,null,null,'Referencia de los técnicos: 1 persona 1 día',null,8),
 ('Motor','LIMPIEZA DE PIEZAS DE MOTOR',8,null,null,'Referencia de los técnicos: 1 persona 1 día',null,9),
 ('Motor','DESARME DE MOTOR 7/8',16,null,null,'Referencia de los técnicos: entre 1 persona 2 día entre 2 1 días',null,10),
 ('Motor','ARMADO DE MOTOR 7/8',32,null,null,'Referencia de los técnicos: entre 1 persona 4 días',null,11),
 ('Motor','TRABAJOS VARIOS DE AVANCE DE MOTOR',1.0,null,null,null,null,12),
 ('Motor','MONTAJE DE BOMBA DE INYECCION',3.0,null,null,null,'inyeccion',13),
 ('Motor','DESMONTAJE DE BOMBA DE INYECCION',3.0,null,null,null,null,14),
 ('Motor','MONTAJE DE TURBO',4.0,null,null,null,null,15),
 ('Motor','DESMONTAJE DE TURBO',4.0,null,null,null,null,16),
 ('Motor','MONTAJE DE BOMBA DE AGUA',2.0,null,null,null,null,17),
 ('Motor','DESMONTAJE DE BOMBA DE AGUA',2.0,null,null,null,null,18),
 ('Motor','MONTAJE DE RADIADOR',1.0,null,null,null,'radiador',19),
 ('Motor','DESMONTAJE DE RADIADOR',1.0,null,null,null,null,20),
 ('Motor','MONTAJE DE INTERCOOLER',1.0,null,null,null,null,21),
 ('Motor','DESMONTAJE DE INTERCOOLER',1.0,null,null,null,null,22),
 ('Motor','MONTAJE DE INYECTORES',3.0,null,null,null,'inyeccion',23),
 ('Motor','DESMONTAJE DE INYECTORES',3.0,null,null,null,null,24),
 ('Motor','MONTAJE DE BOMBA HIDRAULICA',2.0,null,null,null,null,25),
 ('Motor','DESMONTAJE DE BOMBA HIDRAULICA',2.0,null,null,null,null,26),
 ('Motor','MONTAJE DE CAÑERIAS DE INYECTORES',2.0,null,null,null,null,27),
 ('Motor','DESMONTAJE DE CAÑERIA DE INYECTORES',2.0,null,null,null,null,28),
 ('Motor','MONTAJE DE CAÑERIA DE PRESION DE ACEITE',2.0,null,null,null,null,29),
 ('Motor','DESMONTAJE DE CAÑERIA DE PRESION DE ACEITE',2.0,null,null,null,null,30),
 ('Motor','MONTAJE DE CABEZOTE',4.0,null,null,null,null,31),
 ('Motor','DESMONTAJE DE CABEZOTE',4.0,null,null,null,null,32),
 ('Motor','MONTAJE DE CARTER',2.0,null,null,null,null,33),
 ('Motor','DESMONTAJE DE CARTER',2.0,null,null,null,null,34),
 ('Motor','MONTAJE DE RETENEDORES POSTERIORES DE CIGÜEÑAL',4.0,null,null,null,null,35),
 ('Motor','DESMONTAJE DE RETENEDORES POSTERIORES DE CIGÜEÑAL',4.0,null,null,null,null,36),
 ('Motor','MONTAJE DE RETENEDORES DELANTEROS DE CIGÜEÑAL',2.0,null,null,null,null,37),
 ('Motor','DESMONTAJE DE RETENEDORES DELANTEROS DE CIGÜEÑAL',2.0,null,null,null,null,38),
 ('Motor','MONTAJE DE ENFRIADOR DE ACEITE',5.0,null,null,null,null,39),
 ('Motor','DESMONTAJE DE ENFRIADOR DE ACEITE',5.0,null,null,null,null,40),
 ('Motor','MONTAJE DE COMPRESOR DE AIRE',4.0,null,null,null,null,41),
 ('Motor','DESMONTAJE DE COMPRESOR DE AIRE',4.0,null,null,null,null,42),
 ('Motor','CALIBRACION DE VALVULAS DE MOTOR',2.0,null,null,null,null,43),
 ('Motor','CAMBIO DE EMPAQUE DE TAPAVALVULAS MOTOR',1.5,null,null,null,null,44),
 ('Motor','CAMBIO DE EMPAQUE DE CASTILLO MOTOR',3.0,null,null,null,null,45),
 ('Motor','CAMBIO DE RETENEDORES DE INYECTORES',3.0,null,null,null,null,46),
 ('Motor','CAMBIO DE CAÑERIA DE PRESION DE ACEITE DEL ALTERNADOR',1.0,null,null,null,null,47),
 ('Motor','CAMBIO DE CAÑERIA DE PRESION DE ACEITE DEL TURBO',4.0,null,null,null,null,48),
 ('Motor','CAMBIO DE CAÑERIA DE AGUA DE COMPRESOR DE AIRE',2.0,null,null,null,null,49),
 ('Motor','CAMBIO DE CAÑERIAS DE COMBUSTIBLE',2.0,null,null,null,null,50),
 ('Motor','CAMBIO DE BASES DE MOTOR',2.0,null,null,null,null,51),
 ('Motor','CAMBIO DE EMBRAGUE DE VENTILADOR',1.0,null,null,null,null,52),
 ('Motor','MONTAJE DE LA CORAZA DE DISTRIBUCION',4.0,null,null,null,null,53),
 ('Motor','DESMONTAJE DE LA CORAZA DE DISTRIBUCION',4.0,null,null,null,null,54),
 ('Motor','SINCRONIZACION DE PIÑONES DEL TIEMPO DE MOTOR',2.0,null,null,null,null,55),
 ('Motor','INSTALACION DE PISTA DE RETENEDORES',1.0,null,null,null,null,56),
 ('Motor','REPARACION DE ARNES ELECTRONICO DE MOTOR',2.0,null,null,null,null,57),
 ('Motor','MONTAJE DE BASE DE FILTRO DE ACEITE',2.0,null,null,null,null,58),
 ('Motor','DESMONTAJE DE BASE DE FILTRO DE ACEITE',2.0,null,null,null,null,59),
 ('Motor','MONTAJE DE MULTIPLE DE ADMISION',3.0,null,null,null,null,60),
 ('Motor','DESMONTAJE DE MULTIPLE DE ADMISION',3.0,null,null,null,null,61),
 ('Motor','MONTAJE DE MULTIPLE DE ESCAPE',3.0,null,null,null,null,62),
 ('Motor','DESMONTAJE DE MULTIPLE DE ESCAPE',3.0,null,null,null,null,63),
 ('Motor','MONTAJE DE SISTEMA ANTI-RETORNO DE ACEITE',1.0,null,null,null,null,64),
 ('Motor','DESMONTAJE DE SISTEMA ANTI-RETORNO DE ACEITE',1.0,null,null,null,null,65),
 ('Motor','MONTAJE DE SISTEMA DE GASES DE MOTOR (EGR)',2.0,null,null,null,null,66),
 ('Motor','DESMONTAJE DE SISTEMA DE GASES DE MOTOR (EGR)',2.0,null,null,null,null,67),
 ('Motor','MONTAJE DE RIEL DE INYECTORES',2.0,null,null,null,null,68),
 ('Motor','DESMONTAJE DE RIEL DE INYECTORES',2.0,null,null,null,null,69),
 ('Motor','MONTAJE DE MANGUERAS DE ADMISION',1.0,null,null,null,null,70),
 ('Motor','DESMONTAJE DE MANGUERAS DE ADMISION',1.0,null,null,null,null,71),
 ('Motor','MONTAJE DE ARBOL DE LEVAS',3.0,null,null,null,null,72),
 ('Motor','DESMONTAJE DE ARBOL DE LEVAS',3.0,null,null,null,null,73),
 ('Motor','REVISION DE CONSUMO DE COMBUSTIBLE',3.0,null,null,null,null,74),
 ('Motor','MONTAJE DE CHISPEADORES DE ACEITE DE MOTOR',2.0,null,null,null,null,75),
 ('Motor','DESMONTAJE DE CHISPEADORES DE ACEITE DE MOTOR',2.0,null,null,null,null,76),
 ('Motor','INSTALACION DE CAMISAS DE MOTOR',2.0,null,null,null,null,77),
 ('Motor','INSTALACION DE PISTONES DE MOTOR',3.0,null,null,null,null,78),
 ('Motor','INSTALACION DE RINES DE MOTOR',1.0,null,null,null,null,79),
 ('Motor','ENRINADO DE MOTOR',6.0,null,null,null,null,80),
 ('Motor','MONTAJE DE MOTOR',6.0,null,null,null,null,81),
 ('Motor','DESMONTAJE DE MOTOR',6.0,null,null,null,null,82),
 ('Embrague y caja','MONTAJE DE CAJA DE CAMBIO',4.0,null,null,null,null,83),
 ('Embrague y caja','DESMONTAJE DE CAJA DE CAMBIO',4.0,null,null,null,null,84),
 ('Embrague y caja','ARMADO DE CAJA DE CAMBIO',3.0,null,null,null,null,85),
 ('Embrague y caja','DESARMADO DE CAJA DE CAMBIO',6.0,null,null,null,null,86),
 ('Embrague y caja','DESMONTAJE DE PIÑONES (RETRO|1RA|2DA|3RA|4TA|5TA|6TA)',3.0,null,null,null,null,87),
 ('Embrague y caja','CAMBIO DE SINCRONIZADOS (RETRO|1RA|2DA|3RA|4TA|5TA|6TA)',2.0,null,null,null,null,88),
 ('Embrague y caja','CAMBIO DE SEGUROS Y VINCHAS DE SINCRONIZADOS (RETRO|1RA|2DA|3RA|4TA|5TA|6TA)',2.0,null,null,null,null,89),
 ('Embrague y caja','REPARACION DE TAPA SELECTORA DE CAMBIOS',2.0,null,null,null,null,90),
 ('Embrague y caja','MONTAJE DE BRIDA DE CAMBIOS',1.0,null,null,null,null,91),
 ('Embrague y caja','DESMONTAJE DE BRIDA DE CAMBIOS',1.0,null,null,null,null,92),
 ('Embrague y caja','MONTAJE DE RETENEDORES DELANTEROS DE CAJA DE CAMBIOS',4.0,null,null,null,null,93),
 ('Embrague y caja','DESMONTAJE DE RETENEDORES DELANTEROS DE CAJA DE CAMBIOS',4.0,null,null,null,null,94),
 ('Embrague y caja','MONTAJE DE RETENEDORES POSTERIORES DE CAJA DE CAMBIOS',2.0,null,null,null,null,95),
 ('Embrague y caja','DESMONTAJE DE RETENEDORES POSTERIORES DE CAJA DE CAMBIOS',2.0,null,null,null,null,96),
 ('Embrague y caja','CAMBIO DE KIT DE EMBRAGUE (VOLANTE|DISCO|PLATO|RULIMAN)',4.0,null,null,null,'embrague',97),
 ('Embrague y caja','CAMBIO DE CILINDRO PRINCIPAL DE EMBRAGUE',2.5,null,null,null,null,98),
 ('Embrague y caja','CAMBIO DE CILINDRO AUXILIAR DE EMBRAGUE',1.0,null,null,null,null,99),
 ('Embrague y caja','CAMBIO DE RULIMAN DEL CENTRO (CARDAN)',3.0,null,null,null,null,100),
 ('Embrague y caja','CAMBIO DE CRUCETAS DE CARDAN',2.0,null,null,null,null,101),
 ('Corona / diferencial','MONTAJE DE DIFERENCIAL',4.0,null,null,null,null,102),
 ('Corona / diferencial','DESMONTAJE DE DIFERENCIAL',4.0,null,null,null,null,103),
 ('Corona / diferencial','MONTAJE DE EJES POSTERIORES',1.0,null,null,null,null,104),
 ('Corona / diferencial','DESMONTAJE DE EJES POSTERIORES',1.0,null,null,null,null,105),
 ('Corona / diferencial','MONTAJE DE PLANETARIOS Y SATELITES (LAINAS)',4.0,null,null,null,null,106),
 ('Corona / diferencial','DESMONTAJE DE PLANETARIOS Y SATELITES (LAINAS)',4.0,null,null,null,null,107),
 ('Corona / diferencial','CALIBRACION DE CONO',3.0,null,null,null,null,108),
 ('Corona / diferencial','CALIBRACION DE CORONA',2.0,null,null,null,null,109),
 ('Corona / diferencial','CAMBIO DE RODAMIENTOS DE CORONA',2.0,null,null,null,null,110),
 ('Corona / diferencial','CAMBIO DE RETENEDORES DE CORONA',1.0,null,null,null,null,111),
 ('Corona / diferencial','REPARACION DE CORONA',6.0,null,null,null,null,112),
 ('Suspensión','DESMONTAJE DE PAQUETES POSTERIORES',6.0,null,null,null,null,113),
 ('Suspensión','DESMONTAJE DE PAQUETES DELANTEROS',6.0,null,null,null,null,114),
 ('Suspensión','MONTAJE DE PAQUETES POSTERIORES',6.0,null,null,null,null,115),
 ('Suspensión','MONTAJE DE PAQUETES DELANTEROS',6.0,null,null,null,null,116),
 ('Suspensión','CAMBIO DE PINES Y BOCINES DE FRONTAL',6.0,null,null,null,null,117),
 ('Suspensión','CAMBIO DE CAUCHO DE BARRA ESTABILIZADORA',2.0,null,null,null,null,118),
 ('Suspensión','CAMBIO DE BARRA LARGA',2.0,null,null,null,null,119),
 ('Suspensión','CAMBIO DE BARRA CORTA',2.0,null,null,null,null,120),
 ('Suspensión','CAMBIO DE CAJETIN DE DIRECCION',2.0,null,null,null,null,121),
 ('Frenos','DESMONTAJE DEL SISTEMA DE FRENOS',6.0,null,null,null,null,122),
 ('Frenos','MONTAJE DE SISTEMA DE FRENOS',6.0,null,null,null,null,123),
 ('Frenos','LIMPIEZA Y REPARACION DE SISTEMA DE FRENOS (AIRE | HIDRAULICO)',5.0,null,null,null,null,124),
 ('Frenos','CAMBIO DE MANGUERA DE FRENO (AIRE|HIDRAULICO)',1.0,null,null,null,null,125),
 ('Frenos','CAMBIO DE BOOSTER DE FRENO',4.0,null,null,null,null,126),
 ('Motor','CAMBIO DE MANGUERA DE PRESION HIDRAULICA',2.0,null,null,null,null,127),
 ('Frenos','CAMBIO DE PULMONES DE FRENOS',4.0,null,null,null,null,128),
 ('Frenos','CAMBIO DE RACHET DE FRENOS',1.5,null,null,null,null,129),
 ('Frenos','CAMBIO DE TANQUE DE AIRE',1.0,null,null,null,null,130),
 ('Inyección y combustible','CAMBIO DE TANQUE DE COMBUSTIBLE',2.0,null,null,null,null,131),
 ('Frenos','CAMBIO DE FILTRO SECADOR DE AIRE',0.5,null,null,null,null,132),
 ('Sistema neumático (aire)','REVISION DE SISTEMA NEUMATICO',0.5,null,null,null,null,133),
 ('Sistema neumático (aire)','REPARACION DE SISTEMA NEUMATICO',4.0,null,null,null,null,134),
 ('Suspensión','CAMBIO DE AMORTIGUADOR',1.0,null,null,null,null,135),
 ('Suspensión','CAMBIO DE PERNOS DE RUEDAS',4.0,null,null,null,null,136),
 ('Embrague y caja','CAMBIO DE CABLES DE MARCHAS',2.0,null,null,null,null,137),
 ('Embrague y caja','CAMBIO DE MECANISMO DE CAMBIOS',2.0,null,null,null,null,138),
 ('Motor','CAMBIO DE BANDA DE MOTOR',1.0,null,null,null,null,139)
) as x(capsula, nombre, horas, grupo, codigo, nota, prev, orden)
join sistemas s on s.taller = 'mecanica' and s.nombre = x.capsula
-- No duplica: si el trabajo ya existe en cualquier cápsula de mecánica (por ejemplo, porque 011 lo movió), no se vuelve a crear.
where not exists (select 1 from intervenciones i join sistemas si on si.id = i.sistema_id
                   where si.taller = 'mecanica' and lower(i.nombre) = lower(x.nombre));

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 011_tempario_reubicar.sql
set client_min_messages = warning;
-- =====================================================================
-- 011 · Reubica trabajos del tempario en las cápsulas que corresponden
--       (decisión del 23-nov-2026):
--   * cajetín de dirección y barras larga/corta  → Dirección
--   * radiador, bomba de agua e intercooler        → Refrigeración
--   * inyectores, bomba de inyección, cañerías de
--     inyectores y de combustible, consumo         → Inyección y combustible
-- Solo mueve un trabajo si todavía está en su cápsula original (no pisa
-- cambios hechos a mano en Maestros). Las OT ya registradas no cambian.
-- =====================================================================
update intervenciones i set sistema_id = d.id
  from (values
 ('CAMBIO DE BARRA CORTA','Suspensión','Dirección'),
 ('CAMBIO DE BARRA LARGA','Suspensión','Dirección'),
 ('CAMBIO DE CAJETIN DE DIRECCION','Suspensión','Dirección'),
 ('CAMBIO DE CAÑERIAS DE COMBUSTIBLE','Motor','Inyección y combustible'),
 ('CAMBIO DE RETENEDORES DE INYECTORES','Motor','Inyección y combustible'),
 ('DESMONTAJE DE BOMBA DE INYECCION','Motor','Inyección y combustible'),
 ('DESMONTAJE DE CAÑERIA DE INYECTORES','Motor','Inyección y combustible'),
 ('DESMONTAJE DE INYECTORES','Motor','Inyección y combustible'),
 ('DESMONTAJE DE RIEL DE INYECTORES','Motor','Inyección y combustible'),
 ('MONTAJE DE BOMBA DE INYECCION','Motor','Inyección y combustible'),
 ('MONTAJE DE CAÑERIAS DE INYECTORES','Motor','Inyección y combustible'),
 ('MONTAJE DE INYECTORES','Motor','Inyección y combustible'),
 ('MONTAJE DE RIEL DE INYECTORES','Motor','Inyección y combustible'),
 ('REVISION DE CONSUMO DE COMBUSTIBLE','Motor','Inyección y combustible'),
 ('DESMONTAJE DE BOMBA DE AGUA','Motor','Refrigeración'),
 ('DESMONTAJE DE INTERCOOLER','Motor','Refrigeración'),
 ('DESMONTAJE DE RADIADOR','Motor','Refrigeración'),
 ('MONTAJE DE BOMBA DE AGUA','Motor','Refrigeración'),
 ('MONTAJE DE INTERCOOLER','Motor','Refrigeración'),
 ('MONTAJE DE RADIADOR','Motor','Refrigeración')
  ) as x(nombre, desde, hacia)
  join sistemas o on o.taller = 'mecanica' and o.nombre = x.desde
  join sistemas d on d.taller = 'mecanica' and d.nombre = x.hacia
 where i.sistema_id = o.id and i.nombre = x.nombre
   and not exists (select 1 from intervenciones y where y.sistema_id = d.id and lower(y.nombre) = lower(x.nombre));

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 012_permisos_api.sql
set client_min_messages = warning;
-- =====================================================================
-- 012 · Permisos de acceso a las tablas para usuarios con sesión
-- Los proyectos nuevos de Supabase ya no dan acceso automático a las
-- tablas creadas por SQL. Sin esto, la aplicación no puede leer nada
-- (por ejemplo: "Su usuario existe pero no tiene ficha activa").
-- Lo que cada usuario ve o cambia lo siguen decidiendo las reglas por
-- rol (RLS). Nadie recibe permiso de borrar: los registros se anulan.
-- Solo se dan permisos sobre tablas; las vistas tienen sus propios
-- permisos en los archivos anteriores.
-- =====================================================================

grant usage on schema public to authenticated;

do $$
declare t record;
begin
  for t in select table_name from information_schema.tables
           where table_schema = 'public' and table_type = 'BASE TABLE' loop
    execute format('grant select, insert, update on %I to authenticated', t.table_name);
    execute format('revoke delete, truncate on %I from authenticated, anon', t.table_name);
  end loop;
end $$;

grant usage, select on all sequences in schema public to authenticated;

-- (Las tablas nuevas de fases futuras traerán sus propios permisos.)
alter default privileges in schema public grant usage, select on sequences to authenticated;

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 013_fase3a_inventario.sql
set client_min_messages = warning;
-- =====================================================================
-- 013 · Fase 3a · Inventario (kardex de bodega en la base de datos)
--   - Artículos (contables / extracontables) con su costo aparte
--     (solo lo ve quien tiene el permiso "ver_costos").
--   - Saldo inicial 1-ago (bloqueado: solo lo escribe la importación).
--   - Movimientos (entradas y salidas). Saldo = inicial + entradas − salidas.
--   - Importación de inventario_datos.json por lotes, repetible: cada
--     registro se identifica por su id del kardex (I00001, M00001…).
--   - Las colecciones que se usan en la entrega 3c (compras, herramientas,
--     conteos, cambios, Hunter…) se guardan completas en kardex_importado
--     para no perder nada.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Modo importación
-- Durante la importación no se llena la bitácora fila por fila (serían
-- decenas de miles); la importación queda registrada en importaciones_kardex.
-- También permite que un registro anulado vuelva a la vida si el kardex
-- lo trae vivo otra vez.
create or replace function importando() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.importando', true), '') = 'si' $$;

create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if importando() then return null; end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) end, to_jsonb(new), usuario_actual());
  return null;
end $$;

create or replace function tg_anulacion() returns trigger
language plpgsql as $$
begin
  if new.anulado and not old.anulado then
    new.anulado_en := now();
    new.anulado_por := usuario_actual();
  elsif old.anulado and not new.anulado then
    if not importando() then raise exception 'Un registro anulado no se puede reactivar.'; end if;
    new.anulado_en := null; new.anulado_por := null; new.anulado_motivo := null;
  end if;
  return new;
end $$;

-- Clave de un móvil igual que el kardex: DP0176 → DP176, "DC001-GBP1502" → DC1.
create or replace function clave_movil(p text) returns text
language plpgsql immutable as $$
declare t text; partes text[]; m text[];
begin
  t := regexp_replace(upper(trim(coalesce(p, ''))), '[^A-Z0-9-]', '', 'g');
  partes := array_remove(regexp_split_to_array(t, '-+'), '');
  if coalesce(array_length(partes, 1), 0) = 0 then return null; end if;
  m := regexp_match(partes[1], '^([A-Z]+)0*(\d+)$');
  if m is not null and partes[1] !~ '^[A-Z]{3}\d{3,4}$' then return m[1] || m[2]; end if;
  return array_to_string(partes, '');
end $$;

-- ------------------------------------------------- Tablas
create table if not exists importaciones_kardex (
  id               uuid primary key default gen_random_uuid(),
  archivo          text,
  guardado_kardex  timestamptz,
  guardado_por     text,
  estado           text not null default 'en curso' check (estado in ('en curso','completa','con diferencias')),
  resumen          jsonb not null default '{}'::jsonb,
  verificacion     jsonb,
  terminado_en     timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists articulos (
  id                 uuid primary key default gen_random_uuid(),
  id_kardex          text unique,
  codigo             text,
  nombre             text not null,
  tipo               text not null check (tipo in ('CONTABLE','EXTRACONTABLE')),
  maximo             numeric(14,3),
  minimo             numeric(14,3),
  ubicacion          text,
  subcentro          text,
  origen             text,
  fecha_creacion     date,
  kardex_registro    text,
  kardex_modificado  timestamptz,
  importacion_id     uuid references importaciones_kardex(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create unique index if not exists articulos_codigo_unico on articulos (upper(codigo)) where codigo is not null and not anulado;
create index if not exists articulos_nombre on articulos (upper(nombre));

-- Costo del artículo aparte, para que solo lo vea quien tiene "ver_costos".
create table if not exists articulos_costos (
  articulo_id      uuid primary key references articulos(id),
  costo            numeric not null default 0 check (costo >= 0),
  costo_excel      numeric,
  costo_fuente     text,
  costo_revisar    text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists saldo_inicial (
  id                uuid primary key default gen_random_uuid(),
  id_kardex         text unique,
  articulo_id       uuid not null references articulos(id),
  codigo            text,
  nombre            text,
  tipo              text,
  saldo_sistema     numeric(14,3),
  conteo_fisico     numeric(14,3) not null default 0,
  observacion       text,
  costo             numeric,
  criterio          text,
  nota              text,
  fecha_creacion    date,
  conteo_steven     numeric(14,3),
  importacion_id    uuid references importaciones_kardex(id),
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id)
);
create index if not exists saldo_inicial_articulo on saldo_inicial (articulo_id);

create table if not exists movimientos_inventario (
  id                  uuid primary key default gen_random_uuid(),
  id_kardex           text unique,
  fecha               date not null,
  articulo_id         uuid not null references articulos(id),
  entrada             numeric(14,3) not null default 0 check (entrada >= 0),
  salida              numeric(14,3) not null default 0 check (salida >= 0),
  ot_referencia       text,
  orden_trabajo_id    uuid references ordenes_trabajo(id),
  movil               text,
  vehiculo_id         uuid references vehiculos(id),
  proveedor           text,
  factura             text,
  e2                  text,
  s3                  text,
  km                  numeric(14,3),
  llanta              text,
  motivo_llanta       text,
  kit_embrague        text,
  frenos              text,
  aceite              text,
  inyeccion           text,
  observacion         text,
  ajuste              text check (ajuste in ('CONTEO','CIERRE')),
  ajuste_toma         text,
  ajuste_mes          text,
  origen              text not null default 'manual' check (origen in ('kardex','manual','ot')),
  kardex_registro     text,
  kardex_modificado   timestamptz,
  importacion_id      uuid references importaciones_kardex(id),
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  constraint movimientos_una_direccion check ((entrada > 0 and salida = 0) or (salida > 0 and entrada = 0) or origen = 'kardex')
);
create index if not exists movimientos_articulo on movimientos_inventario (articulo_id) where not anulado;
create index if not exists movimientos_fecha on movimientos_inventario (fecha desc);
create index if not exists movimientos_movil on movimientos_inventario (upper(movil));

-- Lo que llega del kardex y se trabaja en la entrega 3c, guardado completo.
create table if not exists kardex_importado (
  id               uuid primary key default gen_random_uuid(),
  coleccion        text not null,
  id_kardex        text not null,
  datos            jsonb not null,
  eliminado        boolean not null default false,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (coleccion, id_kardex)
);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Reglas de un movimiento
-- (Misma definición que en 014: así da igual el orden en que se vuelvan a ejecutar.)
create or replace function desde_ot() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.desde_ot', true), '') = 'si' $$;

-- Solo si todavía no está instalada la versión final (015), para no pisarla al volver a ejecutar.
do $do$ begin if to_regclass('public.inv_cierres') is null then execute $fn$
create or replace function tg_movimiento_inventario() returns trigger
language plpgsql as $$
begin
  if importando() then return new; end if;
  if tg_op = 'UPDATE' and old.origen = 'kardex' and new.anulado = old.anulado then
    new.origen := old.origen;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'ot' and not desde_ot() then
    if new.articulo_id is distinct from old.articulo_id or new.entrada is distinct from old.entrada
       or new.salida is distinct from old.salida or new.orden_trabajo_id is distinct from old.orden_trabajo_id
       or new.anulado is distinct from old.anulado or new.fecha is distinct from old.fecha or new.origen is distinct from old.origen then
      raise exception 'Este movimiento es un despacho a la OT %: corríjalo desde la OT (segmento Repuestos).', coalesce(old.ot_referencia, '');
    end if;
  end if;
  if tg_op = 'INSERT' and new.origen = 'ot' and not desde_ot() then
    raise exception 'Los despachos a una OT se registran desde la OT.';
  end if;
  if new.entrada > 0 and new.salida > 0 then raise exception 'Ponga entrada o salida, no las dos.'; end if;
  if not (new.entrada > 0 or new.salida > 0) then raise exception 'Falta la cantidad.'; end if;
  if new.salida > 0 and new.orden_trabajo_id is null and new.ajuste is null
     and coalesce(trim(new.ot_referencia), '') = '' and coalesce(trim(new.observacion), '') = '' then
    raise exception 'Una salida sin OT necesita el motivo (escríbalo en Observaciones).';
  end if;
  if new.ajuste is not null and tg_op = 'INSERT' then
    raise exception 'Los ajustes de saldo solo los generan los conteos y el cierre de mes.';
  end if;
  if (select tipo from articulos where id = new.articulo_id) is null then
    raise exception 'El artículo no existe.';
  end if;
  new.movil := nullif(upper(trim(new.movil)), '');
  if new.vehiculo_id is null and new.movil is not null then
    select id into new.vehiculo_id from vehiculos where clave_movil(codigo) = clave_movil(new.movil) limit 1;
  end if;
  return new;
end $$
$fn$; end if; end $do$;
drop trigger if exists t3_movimiento on movimientos_inventario;
create trigger t3_movimiento before insert or update on movimientos_inventario
  for each row execute function tg_movimiento_inventario();

-- Un ajuste aprobado (conteo o cierre) solo se cambia con la clave.
create or replace function tg_articulo() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre));
  new.codigo := nullif(upper(trim(new.codigo)), '');
  if new.nombre = '' then raise exception 'Falta el nombre del artículo.'; end if;
  return new;
end $$;
drop trigger if exists t3_articulo on articulos;
create trigger t3_articulo before insert or update on articulos
  for each row execute function tg_articulo();

-- Solo los contables tienen costo.
create or replace function tg_articulo_costo() returns trigger
language plpgsql as $$
begin
  if (select tipo from articulos where id = new.articulo_id) <> 'CONTABLE' then new.costo := 0; end if;
  return new;
end $$;
drop trigger if exists t3_costo on articulos_costos;
create trigger t3_costo before insert or update on articulos_costos
  for each row execute function tg_articulo_costo();

-- ------------------------------------------------- Permisos (RLS)
alter table importaciones_kardex enable row level security;
alter table articulos enable row level security;
alter table articulos_costos enable row level security;
alter table saldo_inicial enable row level security;
alter table movimientos_inventario enable row level security;
alter table kardex_importado enable row level security;

do $$
declare t text;
begin
  foreach t in array array['importaciones_kardex','articulos','articulos_costos','saldo_inicial','movimientos_inventario','kardex_importado'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
  end loop;
end $$;

-- Artículos y movimientos: los lee cualquier usuario activo (la OT los muestra);
-- los escribe bodega (rol bodega, permiso extra bodega) y el maestro.
create policy leer on articulos for select to authenticated using (rol_actual() is not null);
create policy crear on articulos for insert to authenticated with check (tiene_permiso('bodega'));
create policy modificar on articulos for update to authenticated using (tiene_permiso('bodega'));

create policy leer on movimientos_inventario for select to authenticated using (rol_actual() is not null);
create policy crear on movimientos_inventario for insert to authenticated with check (tiene_permiso('bodega'));
create policy modificar on movimientos_inventario for update to authenticated using (tiene_permiso('bodega'));

-- Costos: solo quien tiene ver_costos los lee; los cambia bodega con ver_costos.
create policy leer on articulos_costos for select to authenticated using (tiene_permiso('ver_costos'));
create policy crear on articulos_costos for insert to authenticated with check (tiene_permiso('bodega') and tiene_permiso('ver_costos'));
create policy modificar on articulos_costos for update to authenticated using (tiene_permiso('bodega') and tiene_permiso('ver_costos'));

-- Saldo inicial: bloqueado. Se lee por la vista v_saldo_inicial; nadie lo escribe a mano.
create policy leer on saldo_inicial for select to authenticated using (tiene_permiso('bodega'));

create policy leer on importaciones_kardex for select to authenticated using (tiene_permiso('bodega'));
create policy leer on kardex_importado for select to authenticated using (tiene_permiso('bodega'));

grant select, insert, update on articulos, articulos_costos, movimientos_inventario to authenticated;
revoke all on saldo_inicial, importaciones_kardex, kardex_importado from authenticated;
grant select on importaciones_kardex, kardex_importado to authenticated;
revoke delete, truncate on articulos, articulos_costos, movimientos_inventario from authenticated, anon;

-- ------------------------------------------------- Vistas
drop view if exists v_movimientos_inventario;
drop view if exists v_saldos_articulo;
drop view if exists v_saldo_inicial;
drop view if exists v_resumen_inventario;
drop view if exists v_movimientos_por_mes;
-- El kardex anota algunos km en miles (271.373): se guardan con 3 decimales, sin redondear.
alter table movimientos_inventario alter column km type numeric(14,3);

-- Saldo por artículo: conteo inicial + entradas − salidas (como el kardex).
create view v_saldos_articulo as
with ini as (
  select articulo_id, sum(conteo_fisico) as ini, string_agg(distinct nullif(observacion, ''), ' / ') as status
    from saldo_inicial where not anulado group by articulo_id
), mov as (
  select articulo_id, sum(entrada) as ent, sum(salida) as sal, max(fecha) as ult
    from movimientos_inventario where not anulado group by articulo_id
)
select a.id, a.id_kardex, a.codigo, a.nombre, a.tipo, a.maximo, a.minimo, a.ubicacion, a.subcentro, a.origen,
       a.fecha_creacion, a.anulado,
       coalesce(i.ini, 0) as saldo_inicial, coalesce(m.ent, 0) as entradas, coalesce(m.sal, 0) as salidas,
       round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) as saldo,
       m.ult as ultimo_movimiento, i.status as status_codigo,
       case when round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) < 0 then 'NEGATIVO'
            when round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) = 0 then 'SIN STOCK'
            when a.minimo is not null and round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) < a.minimo then 'BAJO MÍNIMO'
            else 'OK' end as estado,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE'
            then round(round(coalesce(i.ini, 0) + coalesce(m.ent, 0) - coalesce(m.sal, 0), 3) * coalesce(c.costo, 0), 2) end as valor,
       case when (select tiene_permiso('ver_costos')) then c.costo_fuente end as costo_fuente,
       case when (select tiene_permiso('ver_costos')) then c.costo_revisar end as costo_revisar
  from articulos a
  left join ini i on i.articulo_id = a.id
  left join mov m on m.articulo_id = a.id
  left join articulos_costos c on c.articulo_id = a.id
 where (select rol_actual()) is not null;

create view v_saldo_inicial as
select s.id, s.id_kardex, s.articulo_id, s.codigo, s.nombre, s.tipo, s.saldo_sistema, s.conteo_fisico,
       round(s.conteo_fisico - coalesce(s.saldo_sistema, 0), 3) as diferencia,
       s.observacion, s.fecha_creacion,
       case when (select tiene_permiso('ver_costos')) then s.costo end as costo,
       case when (select tiene_permiso('ver_costos')) then round((s.conteo_fisico - coalesce(s.saldo_sistema, 0)) * coalesce(s.costo, 0), 2) end as valor_ajustar,
       s.criterio, s.nota, s.conteo_steven
  from saldo_inicial s
 where not s.anulado and (select tiene_permiso('bodega'));

create view v_movimientos_inventario as
select m.id, m.id_kardex, m.fecha, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       m.entrada, m.salida, m.ot_referencia, m.orden_trabajo_id, o.numero as ot_numero,
       m.movil, m.vehiculo_id, m.proveedor, m.factura, m.e2, m.s3, m.km, m.llanta, m.motivo_llanta,
       m.kit_embrague, m.frenos, m.aceite, m.inyeccion, m.observacion, m.ajuste, m.ajuste_toma, m.ajuste_mes,
       m.origen, coalesce(u.nombre_completo, m.kardex_registro) as registro,
       coalesce(m.actualizado_en, m.creado_en) as modificado_en, m.kardex_modificado,
       m.anulado, m.anulado_motivo, s.saldo as saldo_articulo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then round((m.entrada + m.salida) * coalesce(c.costo, 0), 2) end as valor
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id
  left join usuarios u on u.id = coalesce(m.actualizado_por, m.creado_por) and m.origen <> 'kardex'
  left join (select q.articulo_id, round(sum(q.v), 3) as saldo
               from (select articulo_id, conteo_fisico as v from saldo_inicial where not anulado
                     union all
                     select articulo_id, entrada - salida from movimientos_inventario where not anulado) q
              group by q.articulo_id) s on s.articulo_id = m.articulo_id
 where (select rol_actual()) is not null;

-- Movimientos por mes (sin ajustes), para el Resumen.
create view v_movimientos_por_mes as
select to_char(m.fecha, 'YYYY-MM') as mes, count(*) as lineas,
       count(*) filter (where m.entrada > 0) as entradas, count(*) filter (where m.salida > 0) as salidas,
       case when (select tiene_permiso('ver_costos')) then
         round(sum(case when a.tipo = 'CONTABLE' then m.salida * coalesce(c.costo, 0) else 0 end), 2) end as valor_salidas
  from movimientos_inventario m
  join articulos a on a.id = m.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
 where not m.anulado and m.ajuste is null and m.ajuste_mes is null and (select rol_actual()) is not null
 group by 1;

grant select on v_saldos_articulo, v_saldo_inicial, v_movimientos_inventario, v_movimientos_por_mes to authenticated;

-- ------------------------------------------------- Búsqueda de movimientos (pestaña Movimientos)
-- Filtros: desde, hasta, q (texto), movil, ot, registro, tipo, dir (E/S), s3 ('1' = salidas contables sin S3),
-- aj ('0' sin ajustes, '1' solo ajustes), articulo (uuid), anulados ('1' para verlos).
create or replace function buscar_movimientos(p jsonb, p_limite integer default 300) returns jsonb
language plpgsql stable set search_path = public as $$
declare v jsonb; q text := nullif(trim(p->>'q'), '');
begin
  with f as (
    select * from v_movimientos_inventario m
     where (coalesce(p->>'anulados', '') = '1' or not m.anulado)
       and (nullif(p->>'desde', '') is null or m.fecha >= (p->>'desde')::date)
       and (nullif(p->>'hasta', '') is null or m.fecha <= (p->>'hasta')::date)
       and (nullif(p->>'articulo', '') is null or m.articulo_id = (p->>'articulo')::uuid)
       and (nullif(p->>'tipo', '') is null or m.tipo = p->>'tipo')
       and (coalesce(p->>'dir', '') <> 'E' or m.entrada > 0)
       and (coalesce(p->>'dir', '') <> 'S' or m.salida > 0)
       and (coalesce(p->>'s3', '') <> '1' or (m.salida > 0 and m.tipo = 'CONTABLE' and coalesce(m.s3, '') = '' and m.ajuste is null and m.ajuste_mes is null))
       and (coalesce(p->>'aj', '') <> '1' or m.ajuste is not null or m.ajuste_mes is not null)
       and (coalesce(p->>'aj', '') <> '0' or (m.ajuste is null and m.ajuste_mes is null))
       and (nullif(p->>'movil', '') is null or m.movil ilike '%' || (p->>'movil') || '%')
       and (nullif(p->>'ot', '') is null or coalesce(m.ot_referencia, m.ot_numero, '') ilike '%' || (p->>'ot') || '%')
       and (nullif(p->>'registro', '') is null or m.registro = p->>'registro')
       and (q is null or concat_ws(' ', m.codigo, m.articulo, m.ot_referencia, m.ot_numero, m.movil, m.proveedor, m.factura, m.s3, m.e2, m.observacion, m.registro) ilike '%' || q || '%')
  )
  select jsonb_build_object(
    'total', (select count(*) from f),
    'entradas', (select coalesce(sum(entrada), 0) from f),
    'salidas', (select coalesce(sum(salida), 0) from f),
    'valor_salidas', case when tiene_permiso('ver_costos') then
        (select coalesce(sum(case when salida > 0 and ajuste is null and ajuste_mes is null then valor else 0 end), 0) from f) end,
    'filas', coalesce((select jsonb_agg(to_jsonb(x)) from (select * from f order by fecha desc, modificado_en desc, id_kardex desc nulls first limit p_limite) x), '[]'::jsonb))
  into v;
  return v;
end $$;

-- Opciones para los buscadores (móviles, proveedores, OT y quién registró).
create or replace function opciones_inventario() returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object(
    'moviles', (select coalesce(jsonb_agg(x order by x), '[]') from (
                  select codigo as x from vehiculos union select distinct movil from movimientos_inventario where movil is not null and not anulado) z),
    'proveedores', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct proveedor as x from movimientos_inventario where coalesce(proveedor, '') <> '' and not anulado) z),
    'registros', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct registro as x from v_movimientos_inventario where registro is not null) z),
    'llantas', (select coalesce(jsonb_agg(x order by x), '[]') from (select distinct llanta as x from movimientos_inventario where coalesce(llanta, '') <> '' and not anulado) z))
  where rol_actual() is not null
$$;

grant execute on function buscar_movimientos(jsonb, integer), opciones_inventario() to authenticated;
revoke execute on function buscar_movimientos(jsonb, integer), opciones_inventario() from public, anon;

-- ------------------------------------------------- Importación
create or replace function importar_kardex_iniciar(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  insert into importaciones_kardex (archivo, guardado_kardex, guardado_por, resumen)
  values (p->>'archivo', nullif(p->'meta'->>'guardado', '')::timestamptz, p->'meta'->>'guardadoPor',
          jsonb_build_object('meta', p->'meta'))
  returning id into v_id;
  return v_id;
end $$;

-- Recibe un lote de una colección del JSON y lo guarda (crea o actualiza
-- por id del kardex). Devuelve cuántas filas procesó.
create or replace function importar_kardex_lote(p_importacion uuid, p_coleccion text, p_filas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare n integer := 0; r jsonb; v_art uuid; v_tipo uuid; v_est text; v_cod text;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  if not exists (select 1 from importaciones_kardex where id = p_importacion and estado = 'en curso') then
    raise exception 'La importación no existe o ya terminó.';
  end if;
  perform set_config('taller.importando', 'si', true);

  if p_coleccion = 'items' then
    insert into articulos (id_kardex, codigo, nombre, tipo, maximo, minimo, ubicacion, subcentro, origen, fecha_creacion,
                           kardex_registro, kardex_modificado, importacion_id, anulado, anulado_motivo)
    select x->>'id', nullif(x->>'cod', ''), coalesce(nullif(x->>'art', ''), x->>'cod', x->>'id'),
           case when x->>'tipo' = 'CONTABLE' then 'CONTABLE' else 'EXTRACONTABLE' end,
           (x->>'max')::numeric, (x->>'min')::numeric, x->>'ubic', x->>'subcentro', x->>'origen',
           nullif(x->>'fcrea', '')::date, x->>'by', nullif(x->>'u', '')::timestamptz, p_importacion,
           coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x
     where (x->>'art') is not null or coalesce((x->>'del')::boolean, false) = false
    on conflict (id_kardex) do update set
      codigo = excluded.codigo, nombre = excluded.nombre, tipo = excluded.tipo, maximo = excluded.maximo,
      minimo = excluded.minimo, ubicacion = excluded.ubicacion, subcentro = excluded.subcentro, origen = excluded.origen,
      fecha_creacion = excluded.fecha_creacion, kardex_registro = excluded.kardex_registro,
      kardex_modificado = excluded.kardex_modificado, importacion_id = excluded.importacion_id,
      anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    -- Registros borrados en el kardex que solo traen {id, del}
    update articulos a set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where a.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'art') is null;
    insert into articulos_costos (articulo_id, costo, costo_excel, costo_fuente, costo_revisar)
    select a.id, case when a.tipo = 'CONTABLE' then coalesce((x->>'costo')::numeric, 0) else 0 end,
           (x->>'costoExcel')::numeric, x->>'costoFuente', x->>'costoRevisar'
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'id'
     where (x->>'art') is not null
    on conflict (articulo_id) do update set costo = excluded.costo, costo_excel = excluded.costo_excel,
      costo_fuente = excluded.costo_fuente, costo_revisar = excluded.costo_revisar;
    get diagnostics n = row_count;

  elsif p_coleccion = 'inicial' then
    insert into saldo_inicial (id_kardex, articulo_id, codigo, nombre, tipo, saldo_sistema, conteo_fisico, observacion,
                               costo, criterio, nota, fecha_creacion, conteo_steven, importacion_id, anulado, anulado_motivo)
    select x->>'id', a.id, x->>'cod', x->>'art', x->>'tipo', (x->>'sist')::numeric, coalesce((x->>'fis')::numeric, 0),
           x->>'obs', (x->>'costo')::numeric, x->>'criterio', x->>'nota', nullif(x->>'fcrea', '')::date,
           (x->>'steven')::numeric, p_importacion, coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'itemId'
    on conflict (id_kardex) do update set
      articulo_id = excluded.articulo_id, codigo = excluded.codigo, nombre = excluded.nombre, tipo = excluded.tipo,
      saldo_sistema = excluded.saldo_sistema, conteo_fisico = excluded.conteo_fisico, observacion = excluded.observacion,
      costo = excluded.costo, criterio = excluded.criterio, nota = excluded.nota, fecha_creacion = excluded.fecha_creacion,
      conteo_steven = excluded.conteo_steven, importacion_id = excluded.importacion_id,
      anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    get diagnostics n = row_count;
    update saldo_inicial s set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where s.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'itemId') is null;

  elsif p_coleccion = 'movs' then
    insert into movimientos_inventario (id_kardex, fecha, articulo_id, entrada, salida, ot_referencia, movil, vehiculo_id,
      proveedor, factura, e2, s3, km, llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion,
      ajuste, ajuste_toma, ajuste_mes, origen, kardex_registro, kardex_modificado, importacion_id, anulado, anulado_motivo)
    with veh as materialized (select distinct on (clave_movil(codigo)) clave_movil(codigo) as k, id from vehiculos order by clave_movil(codigo), creado_en)
    select x->>'id', (x->>'fecha')::date, a.id, coalesce((x->>'ent')::numeric, 0), coalesce((x->>'sal')::numeric, 0),
           nullif(x->>'ot', ''), nullif(upper(trim(x->>'movil')), ''),
           veh.id,
           x->>'prov', x->>'fact', x->>'e2', x->>'s3',
           case when (x->>'km') ~ '^\s*-?[0-9]+([.,][0-9]+)?\s*$' then replace(trim(x->>'km'), ',', '.')::numeric end,
           x->>'llanta', x->>'motivo', x->>'kit', x->>'frenos', x->>'aceite', x->>'inyeccion',
           concat_ws(' · ', nullif(x->>'obs', ''),
                     case when (x->>'km') is not null and (x->>'km') !~ '^\s*-?[0-9]+([.,][0-9]+)?\s*$' then 'Km anotado: ' || (x->>'km') end),
           nullif(x->>'ajuste', ''), x->>'ajusteToma', x->>'ajusteMes', 'kardex', x->>'by',
           nullif(x->>'u', '')::timestamptz, p_importacion, coalesce((x->>'del')::boolean, false),
           case when coalesce((x->>'del')::boolean, false) then 'Eliminado en el kardex' end
      from jsonb_array_elements(p_filas) x join articulos a on a.id_kardex = x->>'itemId'
      left join veh on veh.k = clave_movil(x->>'movil')
    on conflict (id_kardex) do update set
      fecha = excluded.fecha, articulo_id = excluded.articulo_id, entrada = excluded.entrada, salida = excluded.salida,
      ot_referencia = excluded.ot_referencia, movil = excluded.movil, vehiculo_id = excluded.vehiculo_id,
      proveedor = excluded.proveedor, factura = excluded.factura, e2 = excluded.e2, s3 = excluded.s3, km = excluded.km,
      llanta = excluded.llanta, motivo_llanta = excluded.motivo_llanta, kit_embrague = excluded.kit_embrague,
      frenos = excluded.frenos, aceite = excluded.aceite, inyeccion = excluded.inyeccion, observacion = excluded.observacion,
      ajuste = excluded.ajuste, ajuste_toma = excluded.ajuste_toma, ajuste_mes = excluded.ajuste_mes,
      kardex_registro = excluded.kardex_registro, kardex_modificado = excluded.kardex_modificado,
      importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;
    get diagnostics n = row_count;
    update movimientos_inventario m set anulado = true, anulado_motivo = 'Eliminado en el kardex', importacion_id = p_importacion
      from jsonb_array_elements(p_filas) x
     where m.id_kardex = x->>'id' and coalesce((x->>'del')::boolean, false) and (x->>'itemId') is null;

  elsif p_coleccion = 'flota' then
    -- La flota pasa a Maestros → Vehículos. Solo se crean las unidades que faltan;
    -- de las que ya existen se completa la placa si está vacía.
    for r in select * from jsonb_array_elements(p_filas) loop
      continue when coalesce((r->>'del')::boolean, false) or coalesce(r->>'codigo', '') = '';
      v_cod := upper(trim(r->>'codigo'));
      if exists (select 1 from vehiculos where clave_movil(codigo) = clave_movil(v_cod)) then
        update vehiculos set placa = upper(trim(r->>'placa'))
         where clave_movil(codigo) = clave_movil(v_cod) and placa is null and coalesce(r->>'placa', '') <> ''
           and not exists (select 1 from vehiculos w where w.placa = upper(trim(r->>'placa')));
        continue;
      end if;
      select id into v_tipo from tipos_vehiculo where v_cod like prefijo_codigo || '%' order by length(prefijo_codigo) desc limit 1;
      if v_tipo is null then
        select id into v_tipo from tipos_vehiculo
         where prefijo_codigo = case r->>'tipo' when 'Cabezal' then 'DC' when 'Montacarga' then 'MC' else 'DP' end;
      end if;
      v_est := case lower(coalesce(r->>'estado', 'activo')) when 'parado' then 'parado' when 'venta' then 'venta'
                    when 'tramite' then 'tramite' when 'trámite' then 'tramite' else 'activo' end;
      insert into vehiculos (codigo, placa, tipo_vehiculo_id, estado, estado_desde, observaciones)
      values (v_cod,
              case when coalesce(r->>'placa', '') <> '' and not exists (select 1 from vehiculos w where w.placa = upper(trim(r->>'placa')))
                   then upper(trim(r->>'placa')) end,
              v_tipo, v_est, current_date, 'Importado de la flota del kardex');
      n := n + 1;
    end loop;
    -- Los movimientos ya importados se enlazan con las unidades nuevas.
    update movimientos_inventario m set vehiculo_id = v.id
      from (select distinct on (clave_movil(codigo)) clave_movil(codigo) as k, id from vehiculos order by clave_movil(codigo), creado_en) v
     where m.vehiculo_id is null and m.movil is not null and v.k = clave_movil(m.movil);

  elsif p_coleccion = 'listas' then
    -- Las listas del kardex se suman a Maestros → Listas (sin repetir).
    insert into listas_valores (lista, valor, orden)
    select l.lista, v.valor, v.ord::int
      from (values ('motivoLlanta','motivo_llanta'), ('kitEmbrague','kit_embrague'), ('criterio','criterio'),
                   ('estadoCompra','estado_compra'), ('estadoHerr','estado_herramienta'),
                   ('frenos','frenos'), ('aceite','aceite'), ('inyeccion','inyeccion')) l(clave, lista)
      cross join lateral jsonb_array_elements_text(case when jsonb_typeof(p_filas->0->l.clave) = 'array' then p_filas->0->l.clave else '[]'::jsonb end)
           with ordinality v(valor, ord)
     where not exists (select 1 from listas_valores x where x.lista = l.lista and upper(x.valor) = upper(v.valor));
    get diagnostics n = row_count;
    insert into kardex_importado (coleccion, id_kardex, datos, importacion_id)
    values ('listas', 'listas', (p_filas->0) - 'pinHash' - 'recHash', p_importacion)
    on conflict (coleccion, id_kardex) do update set datos = excluded.datos, importacion_id = excluded.importacion_id, eliminado = false;

  elsif p_coleccion in ('compras','herr','perdidas','cierres','conteos','cambios','recorrido','planes','tomas','tomaLineas') then
    insert into kardex_importado (coleccion, id_kardex, datos, eliminado, importacion_id)
    select p_coleccion, x->>'id', x, coalesce((x->>'del')::boolean, false), p_importacion
      from jsonb_array_elements(p_filas) x where x->>'id' is not null
    on conflict (coleccion, id_kardex) do update set datos = excluded.datos, eliminado = excluded.eliminado,
      importacion_id = excluded.importacion_id;
    get diagnostics n = row_count;
  else
    raise exception 'Colección desconocida: %', p_coleccion;
  end if;

  update importaciones_kardex
     set resumen = jsonb_set(resumen, array['filas', p_coleccion],
                             to_jsonb(coalesce((resumen->'filas'->>p_coleccion)::int, 0) + n), true)
   where id = p_importacion and resumen ? 'filas';
  update importaciones_kardex
     set resumen = resumen || jsonb_build_object('filas', jsonb_build_object(p_coleccion, n))
   where id = p_importacion and not resumen ? 'filas';
  return n;
end $$;

-- Cierra la importación:
--  1) anula lo importado antes que ya no viene en el archivo,
--  2) compara el saldo de cada artículo calculado en el navegador con el
--     archivo (p_antes = {"I00001": 149.1, …}) contra el saldo de la base.
create or replace function importar_kardex_finalizar(p_importacion uuid, p_antes jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_dif jsonb; v_n int; v_ok int;
begin
  if not es_maestro() then raise exception 'Solo el maestro importa el kardex.'; end if;
  perform set_config('taller.importando', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where origen = 'kardex' and not anulado and importacion_id is distinct from p_importacion;
  update saldo_inicial set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where not anulado and importacion_id is distinct from p_importacion;
  update articulos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
   where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion
     and not exists (select 1 from movimientos_inventario m where m.articulo_id = articulos.id and not m.anulado);
  update kardex_importado set eliminado = true
   where importacion_id is distinct from p_importacion and not eliminado;

  with antes as (
    select key as id_kardex, round(value::text::numeric, 3) as saldo from jsonb_each(p_antes)
  ), despues as (
    select a.id_kardex, a.codigo, a.nombre, a.tipo, round(coalesce(q.cant, 0), 3) as saldo
      from articulos a
      left join (select z.articulo_id, sum(z.cant) as cant
                   from (select articulo_id, conteo_fisico as cant from saldo_inicial where not anulado
                         union all
                         select articulo_id, entrada - salida from movimientos_inventario where not anulado) z
                  group by z.articulo_id) q on q.articulo_id = a.id
     where a.id_kardex is not null and not a.anulado
  ), cruce as (
    select coalesce(x.id_kardex, d.id_kardex) as id_kardex, d.codigo, d.nombre, d.tipo,
           x.saldo as antes, d.saldo as despues
      from antes x full join despues d on d.id_kardex = x.id_kardex
  )
  select count(*), count(*) filter (where antes is not distinct from despues),
         coalesce(jsonb_agg(jsonb_build_object('id', id_kardex, 'codigo', codigo, 'nombre', nombre, 'tipo', tipo,
                                               'antes', antes, 'despues', despues))
                  filter (where antes is distinct from despues), '[]'::jsonb)
    into v_n, v_ok, v_dif from cruce;

  v := jsonb_build_object('articulos', v_n, 'coinciden', v_ok, 'diferencias', v_dif,
         'conteos', jsonb_build_object(
           'articulos', (select count(*) from articulos where id_kardex is not null and not anulado),
           'contables', (select count(*) from articulos where id_kardex is not null and not anulado and tipo = 'CONTABLE'),
           'saldo_inicial', (select count(*) from saldo_inicial where not anulado),
           'movimientos', (select count(*) from movimientos_inventario where origen = 'kardex' and not anulado),
           'otras', (select jsonb_object_agg(coleccion, n) from (select coleccion, count(*) n from kardex_importado where not eliminado group by 1) z)));
  if to_regprocedure('aplicar_kardex_importado(uuid)') is not null then
    v := v || jsonb_build_object('kardex_3c', aplicar_kardex_importado(p_importacion));
  end if;
  update importaciones_kardex
     set estado = case when v_n = v_ok then 'completa' else 'con diferencias' end,
         verificacion = v, terminado_en = now()
   where id = p_importacion;
  return v;
end $$;

-- Saldos (con el mismo cálculo) para el reporte "antes / después" sin bajar todo.
grant execute on function importar_kardex_iniciar(jsonb), importar_kardex_lote(uuid,text,jsonb),
      importar_kardex_finalizar(uuid,jsonb), clave_movil(text) to authenticated;
revoke execute on function importar_kardex_iniciar(jsonb), importar_kardex_lote(uuid,text,jsonb),
       importar_kardex_finalizar(uuid,jsonb) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table articulos is 'Artículos de bodega (kardex). CONTABLE = tiene código en el sistema contable y costo; EXTRACONTABLE = solo control físico.';
comment on column articulos.id_kardex is 'Identificador del artículo en el kardex anterior (I00001…). Sirve para volver a importar sin duplicar.';
comment on table articulos_costos is 'Costo unitario (promedio del sistema contable) de cada artículo. Solo lo ven quienes tienen el permiso Ver costos.';
comment on table saldo_inicial is 'Conteo oficial del 1 de agosto de 2026: línea base del control. Bloqueado; solo lo escribe la importación.';
comment on table movimientos_inventario is 'Entradas y salidas de bodega. Saldo = saldo inicial + entradas − salidas. Nada se borra: se anula con motivo.';
comment on column movimientos_inventario.origen is 'kardex = importado del archivo anterior; manual = ingresado en Inventarios; ot = generado desde la OT (bodega).';
comment on column movimientos_inventario.ajuste is 'CONTEO o CIERRE: ajuste de saldo aprobado con clave.';
comment on table kardex_importado is 'Colecciones del kardex anterior guardadas completas (compras, herramientas, conteos, cambios, Hunter…) hasta que su pantalla esté construida.';
comment on table importaciones_kardex is 'Cada importación de inventario_datos.json, con su reporte de verificación de saldos.';

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 014_fase3b_bodega.sql
set client_min_messages = warning;
-- =====================================================================
-- 014 · Fase 3b · Bodega y repuestos en la OT (segmento 6)
--   - El bodeguero agrega líneas de repuesto a la OT: artículo, cantidad,
--     técnico que retira y trabajo (o taller) al que va.
--   - Cada línea genera sola la salida en el kardex con la OT, el móvil y
--     el km del segmento 1. El S3 queda vacío para completarlo después.
--   - Corregir la cantidad actualiza la misma salida; anular la línea anula
--     la salida; la devolución genera una entrada enlazada a la OT.
--   - Costo: contables = cantidad × costo promedio vigente (se guarda en la
--     línea); extracontables sin costo. Solo lo ve quien tiene ver_costos.
-- Se puede ejecutar más de una vez.
-- =====================================================================

create table if not exists ot_repuestos (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  numero_linea       integer not null,
  articulo_id        uuid not null references articulos(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  tecnico_id         uuid references tecnicos(id),
  trabajo_id         uuid references ot_trabajos(id),
  taller             text not null check (taller in ('mecanica','soldadura')),
  costo_unitario     numeric not null default 0,
  llanta             text,
  motivo_llanta      text,
  kit_embrague       text,
  frenos             text,
  aceite             text,
  inyeccion          text,
  observacion        text,
  movimiento_id      uuid references movimientos_inventario(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists ot_repuestos_ot on ot_repuestos (orden_trabajo_id);

create table if not exists ot_repuestos_devoluciones (
  id                 uuid primary key default gen_random_uuid(),
  repuesto_id        uuid not null references ot_repuestos(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  motivo             text not null check (length(trim(motivo)) > 0),
  movimiento_id      uuid references movimientos_inventario(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create index if not exists ot_repuestos_dev_rep on ot_repuestos_devoluciones (repuesto_id);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Solo se escriben por las funciones de abajo; se leen por la vista v_ot_repuestos.
alter table ot_repuestos enable row level security;
alter table ot_repuestos_devoluciones enable row level security;
drop policy if exists leer on ot_repuestos;
drop policy if exists leer on ot_repuestos_devoluciones;
revoke all on ot_repuestos, ot_repuestos_devoluciones from authenticated, anon;

-- ------------------------------------------------- Despachos desde la OT: no se tocan desde Movimientos
-- Un movimiento que nació en la OT solo cambia de cantidad, artículo, OT o anulación
-- desde la propia OT. Sí se puede completar el S3, el E2 y la observación.
create or replace function desde_ot() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.desde_ot', true), '') = 'si' $$;

-- Solo si todavía no está instalada la versión final (015), para no pisarla al volver a ejecutar.
do $do$ begin if to_regclass('public.inv_cierres') is null then execute $fn$
create or replace function tg_movimiento_inventario() returns trigger
language plpgsql as $$
begin
  if importando() then return new; end if;
  if tg_op = 'UPDATE' and old.origen = 'kardex' and new.anulado = old.anulado then
    new.origen := old.origen;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'ot' and not desde_ot() then
    if new.articulo_id is distinct from old.articulo_id or new.entrada is distinct from old.entrada
       or new.salida is distinct from old.salida or new.orden_trabajo_id is distinct from old.orden_trabajo_id
       or new.anulado is distinct from old.anulado or new.fecha is distinct from old.fecha or new.origen is distinct from old.origen then
      raise exception 'Este movimiento es un despacho a la OT %: corríjalo desde la OT (segmento Repuestos).', coalesce(old.ot_referencia, '');
    end if;
  end if;
  if tg_op = 'INSERT' and new.origen = 'ot' and not desde_ot() then
    raise exception 'Los despachos a una OT se registran desde la OT.';
  end if;
  if new.entrada > 0 and new.salida > 0 then raise exception 'Ponga entrada o salida, no las dos.'; end if;
  if not (new.entrada > 0 or new.salida > 0) then raise exception 'Falta la cantidad.'; end if;
  if new.salida > 0 and new.orden_trabajo_id is null and new.ajuste is null
     and coalesce(trim(new.ot_referencia), '') = '' and coalesce(trim(new.observacion), '') = '' then
    raise exception 'Una salida sin OT necesita el motivo (escríbalo en Observaciones).';
  end if;
  if new.ajuste is not null and tg_op = 'INSERT' then
    raise exception 'Los ajustes de saldo solo los generan los conteos y el cierre de mes.';
  end if;
  if (select tipo from articulos where id = new.articulo_id) is null then
    raise exception 'El artículo no existe.';
  end if;
  new.movil := nullif(upper(trim(new.movil)), '');
  if new.vehiculo_id is null and new.movil is not null then
    select id into new.vehiculo_id from vehiculos where clave_movil(codigo) = clave_movil(new.movil) limit 1;
  end if;
  return new;
end $$
$fn$; end if; end $do$;

-- ------------------------------------------------- Funciones de bodega
-- Datos de la OT que van a la salida del kardex.
create or replace function _datos_ot_kardex(p_ot uuid, out numero text, out movil text, out vehiculo_id uuid, out km numeric)
language sql stable security definer set search_path = public as $$
  select o.numero, v.codigo, v.id, o.lectura
    from ordenes_trabajo o left join vehiculos v on v.id = o.vehiculo_id where o.id = p_ot
$$;

create or replace function _texto_salida(p_rep ot_repuestos) returns text
language sql stable security definer set search_path = public as $$
  select concat_ws(' · ', 'Despacho a ' || o.numero,
                   'retira ' || coalesce(te.codigo, te.nombres),
                   case when t.id is not null then 'trabajo ' || t.numero_linea || ' ' || t.intervencion_nombre
                        else 'taller ' || p_rep.taller end,
                   nullif(p_rep.observacion, ''))
    from ordenes_trabajo o
    left join tecnicos te on te.id = p_rep.tecnico_id
    left join ot_trabajos t on t.id = p_rep.trabajo_id
   where o.id = p_rep.orden_trabajo_id
$$;

-- Agrega una línea de repuesto a la OT y genera la salida del kardex.
-- p: {orden_trabajo_id, articulo_id, cantidad, tecnico_id, trabajo_id, taller, observacion,
--     llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion}
create or replace function despachar_repuesto(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_rep ot_repuestos; v_trab ot_trabajos; d record;
        v_taller text; v_mov uuid; v_saldo numeric; v_tipo text; v_costo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha repuestos.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se le despachan repuestos.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select tipo into v_tipo from articulos where id = (p->>'articulo_id')::uuid and not anulado;
  if v_tipo is null then raise exception 'El artículo no existe.'; end if;
  if nullif(p->>'tecnico_id', '') is null then raise exception 'Elija el técnico que retira.'; end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := p->>'taller';
    if coalesce(v_taller, '') not in ('mecanica','soldadura') then raise exception 'Elija el trabajo o el taller al que va el repuesto.'; end if;
  end if;
  v_costo := case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end;

  perform set_config('taller.desde_ot', 'si', true);
  perform pg_advisory_xact_lock(hashtext('ot_repuestos' || v_ot::text));
  insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, tecnico_id, trabajo_id, taller, costo_unitario,
                            llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion)
  values (v_ot, coalesce((select max(numero_linea) from ot_repuestos where orden_trabajo_id = v_ot), 0) + 1,
          (p->>'articulo_id')::uuid, (p->>'cantidad')::numeric, (p->>'tecnico_id')::uuid, v_trab.id, v_taller, v_costo,
          nullif(trim(p->>'llanta'), ''), nullif(p->>'motivo_llanta', ''), nullif(p->>'kit_embrague', ''),
          nullif(p->>'frenos', ''), nullif(p->>'aceite', ''), nullif(p->>'inyeccion', ''), nullif(trim(p->>'observacion'), ''))
  returning * into v_rep;

  select * into d from _datos_ot_kardex(v_ot);
  insert into movimientos_inventario (fecha, articulo_id, salida, orden_trabajo_id, ot_referencia, movil, vehiculo_id, km,
                                      llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, v_rep.articulo_id, v_rep.cantidad, v_ot, d.numero, d.movil, d.vehiculo_id, d.km,
          v_rep.llanta, v_rep.motivo_llanta, v_rep.kit_embrague, v_rep.frenos, v_rep.aceite, v_rep.inyeccion, _texto_salida(v_rep), 'ot')
  returning id into v_mov;
  update ot_repuestos set movimiento_id = v_mov where id = v_rep.id;

  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'numero_linea', v_rep.numero_linea, 'saldo', v_saldo);
end $$;

-- Corrige una línea: cantidad, técnico, trabajo/taller y datos de componente. Actualiza la misma salida.
create or replace function editar_repuesto(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_trab ot_trabajos; v_taller text; v_dev numeric; v_saldo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega corrige repuestos.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if (p->>'cantidad')::numeric < v_dev then
    raise exception 'Ya se devolvieron % unidades: la cantidad no puede ser menor.', v_dev;
  end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_rep.orden_trabajo_id and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := coalesce(nullif(p->>'taller', ''), v_rep.taller);
  end if;
  perform set_config('taller.desde_ot', 'si', true);
  update ot_repuestos set cantidad = (p->>'cantidad')::numeric,
         tecnico_id = coalesce(nullif(p->>'tecnico_id', '')::uuid, tecnico_id), trabajo_id = v_trab.id, taller = v_taller,
         llanta = nullif(trim(p->>'llanta'), ''), motivo_llanta = nullif(p->>'motivo_llanta', ''), kit_embrague = nullif(p->>'kit_embrague', ''),
         frenos = nullif(p->>'frenos', ''), aceite = nullif(p->>'aceite', ''), inyeccion = nullif(p->>'inyeccion', ''),
         observacion = nullif(trim(p->>'observacion'), '')
   where id = p_id returning * into v_rep;
  update movimientos_inventario set salida = v_rep.cantidad, llanta = v_rep.llanta, motivo_llanta = v_rep.motivo_llanta,
         kit_embrague = v_rep.kit_embrague, frenos = v_rep.frenos, aceite = v_rep.aceite, inyeccion = v_rep.inyeccion,
         observacion = _texto_salida(v_rep)
   where id = v_rep.movimiento_id;
  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'saldo', v_saldo);
end $$;

-- Anula la línea, su salida y sus devoluciones.
create or replace function anular_repuesto(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega anula repuestos.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  perform set_config('taller.desde_ot', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Línea de repuesto anulada en la OT: ' || trim(p_motivo)
   where not anulado and (id = v_rep.movimiento_id or id in (select movimiento_id from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado));
  update ot_repuestos_devoluciones set anulado = true, anulado_motivo = 'Línea anulada: ' || trim(p_motivo) where repuesto_id = p_id and not anulado;
  update ot_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- Devolución a bodega: entrada enlazada a la misma OT; resta de la línea.
create or replace function devolver_repuesto(p_id uuid, p_cantidad numeric, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_dev numeric; d record; v_mov uuid; v_saldo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega registra devoluciones.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la devolución.'; end if;
  if coalesce(p_cantidad, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if v_dev + p_cantidad > v_rep.cantidad then
    raise exception 'Solo se pueden devolver % unidades (despachadas %, ya devueltas %).', v_rep.cantidad - v_dev, v_rep.cantidad, v_dev;
  end if;
  perform set_config('taller.desde_ot', 'si', true);
  select * into d from _datos_ot_kardex(v_rep.orden_trabajo_id);
  insert into movimientos_inventario (fecha, articulo_id, entrada, orden_trabajo_id, ot_referencia, movil, vehiculo_id, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, v_rep.articulo_id, p_cantidad, v_rep.orden_trabajo_id, d.numero, d.movil, d.vehiculo_id,
          'Devolución de ' || d.numero || ' (línea ' || v_rep.numero_linea || '): ' || trim(p_motivo), 'ot')
  returning id into v_mov;
  insert into ot_repuestos_devoluciones (repuesto_id, cantidad, motivo, movimiento_id) values (p_id, p_cantidad, trim(p_motivo), v_mov);
  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('saldo', v_saldo);
end $$;

-- ------------------------------------------------- Vistas
drop view if exists v_ot_repuestos;
drop view if exists v_bodega_ot;

-- Líneas de repuesto de una OT (costos solo con ver_costos).
create view v_ot_repuestos as
select r.id, r.orden_trabajo_id, r.numero_linea, r.articulo_id, a.codigo, a.nombre as articulo, a.tipo,
       r.cantidad, coalesce(dv.devuelto, 0) as devuelto, r.cantidad - coalesce(dv.devuelto, 0) as neto,
       r.tecnico_id, te.codigo as tecnico_codigo, te.nombres as tecnico_nombre,
       r.trabajo_id, t.numero_linea as trabajo_linea, t.sistema_nombre as trabajo_sistema, t.intervencion_nombre as trabajo_intervencion,
       r.taller, r.llanta, r.motivo_llanta, r.kit_embrague, r.frenos, r.aceite, r.inyeccion, r.observacion,
       r.movimiento_id, m.fecha, m.s3, coalesce(u.nombre_completo, '') as despachado_por, r.creado_en,
       r.anulado, r.anulado_motivo,
       coalesce(dv.detalle, '[]'::jsonb) as devoluciones,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then r.costo_unitario end as costo_unitario,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE'
            then round((r.cantidad - coalesce(dv.devuelto, 0)) * r.costo_unitario, 2) end as costo_total
  from ot_repuestos r
  join articulos a on a.id = r.articulo_id
  left join tecnicos te on te.id = r.tecnico_id
  left join ot_trabajos t on t.id = r.trabajo_id
  left join movimientos_inventario m on m.id = r.movimiento_id
  left join usuarios u on u.id = r.creado_por
  left join lateral (
    select sum(d.cantidad) as devuelto,
           jsonb_agg(jsonb_build_object('cantidad', d.cantidad, 'motivo', d.motivo, 'fecha', d.creado_en) order by d.creado_en) as detalle
      from ot_repuestos_devoluciones d where d.repuesto_id = r.id and not d.anulado) dv on true
 where (select rol_actual()) is not null;

-- Tablero de bodega: OT abiertas con sus repuestos.
create view v_bodega_ot as
select o.id, o.numero, o.estado, o.motivo_ingreso, o.fecha_apertura, o.lectura, o.fabricacion_descripcion, o.fabricacion_cantidad,
       v.codigo, v.placa, tv.nombre as tipo_vehiculo,
       floor(extract(epoch from (now() - o.fecha_apertura)) / 86400)::int as dias_abierta,
       (o.estado = 'esperando_repuestos') as esperando_repuestos,
       (select count(*) from ot_repuestos r where r.orden_trabajo_id = o.id and not r.anulado) as lineas_repuesto,
       (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'mecanica') as trabajos_mecanica,
       (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'soldadura') as trabajos_soldadura,
       (select max(r.creado_en) from ot_repuestos r where r.orden_trabajo_id = o.id and not r.anulado) as ultimo_despacho
  from ordenes_trabajo o
  left join vehiculos v on v.id = o.vehiculo_id
  left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id
 where o.estado <> 'entregado' and not o.anulado and coalesce(o.formato, 'segmentos') = 'segmentos'
   and (select rol_actual()) is not null;

grant select on v_ot_repuestos, v_bodega_ot to authenticated;
grant execute on function despachar_repuesto(jsonb), editar_repuesto(uuid, jsonb), anular_repuesto(uuid, text),
      devolver_repuesto(uuid, numeric, text) to authenticated;
revoke execute on function despachar_repuesto(jsonb), editar_repuesto(uuid, jsonb), anular_repuesto(uuid, text),
       devolver_repuesto(uuid, numeric, text), _datos_ot_kardex(uuid), _texto_salida(ot_repuestos) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table ot_repuestos is 'Segmento 6 de la OT: repuestos e insumos despachados por bodega. Cada línea genera su salida en el kardex (movimiento_id).';
comment on column ot_repuestos.tecnico_id is 'Técnico que retiró el repuesto en ventanilla.';
comment on column ot_repuestos.trabajo_id is 'Trabajo de la OT (segmento 4 o 5) al que va el repuesto. Vacío si no corresponde a un trabajo concreto.';
comment on column ot_repuestos.taller is 'mecanica | soldadura. Sale del trabajo, o lo elige el bodeguero.';
comment on column ot_repuestos.costo_unitario is 'Costo promedio usado al despachar (solo contables; extracontables = 0, sin costo).';
comment on table ot_repuestos_devoluciones is 'Devoluciones a bodega de una línea de repuesto: cada una genera una entrada en el kardex enlazada a la OT.';

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 015_fase3c_kardex.sql
set client_min_messages = warning;
-- =====================================================================
-- 015 · Fase 3c · El resto del kardex de bodega
--   - Hojas de conteo a ciegas con aprobación por clave (ajustes CONTEO).
--   - Comparación mensual (físico vs sistema), carga del kardex del sistema
--     contable (costo promedio y saldo), ajuste del kardex al físico (CIERRE),
--     cierre y reapertura de mes con clave. Mes cerrado = movimientos bloqueados.
--   - Al cargar el kardex del sistema de un mes se recalcula el costo de los
--     repuestos de las OT de ese mes; al cerrar el mes queda fijo.
--   - Compras, préstamo de herramientas y pérdida de insumos.
--   - Registro de componentes: cambios, km diarios de Hunter, plan semanal y
--     parámetros del pronóstico.
--   - Lo que ya se importó del kardex (kardex_importado) pasa a estas tablas.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Ayudas para leer el JSON del kardex
create or replace function _num(p text) returns numeric
language plpgsql immutable as $$
declare s text := replace(replace(trim(coalesce(p, '')), '$', ''), ' ', '');
begin
  if s = '' then return null; end if;
  if s ~ ',' and s ~ '\.' then
    if strpos(reverse(s), ',') < strpos(reverse(s), '.') then s := replace(replace(s, '.', ''), ',', '.'); else s := replace(s, ',', ''); end if;
  elsif s ~ ',' then s := replace(s, ',', '.');
  end if;
  return s::numeric;
exception when others then return null;
end $$;

create or replace function _fecha(p text) returns date
language plpgsql immutable as $$
begin
  if p is null or trim(p) = '' then return null; end if;
  return left(trim(p), 10)::date;
exception when others then return null;
end $$;

-- ------------------------------------------------- Tablas
create table if not exists inv_tomas (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  nombre           text not null,
  responsable      text,
  estado           text not null default 'EN CONTEO' check (estado in ('EN CONTEO','POR APROBAR','APROBADO','ANULADO')),
  ciego            boolean not null default true,
  creado_por_texto text,
  enviado_por      text,
  enviado_fecha    date,
  aprobado_por     text,
  aprobado_fecha   date,
  n_ajustes        integer,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists inv_toma_lineas (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  toma_id          uuid not null references inv_tomas(id),
  articulo_id      uuid not null references articulos(id),
  fisico           numeric(14,3),
  calculado        numeric(14,3),
  fecha_conteo     date,
  contado_por      text,
  observacion      text,
  ajuste           text check (ajuste in ('AJUSTADO','RECHAZADO')),
  movimiento_id    uuid references movimientos_inventario(id),
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (toma_id, articulo_id)
);

create table if not exists inv_conteos_mes (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  mes              text not null check (mes ~ '^\d{4}-\d{2}$'),
  articulo_id      uuid not null references articulos(id),
  saldo_sistema    numeric(14,3),
  fisico           numeric(14,3),
  criterio         text,
  observacion      text,
  importacion_id   uuid references importaciones_kardex(id),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (mes, articulo_id)
);

create table if not exists inv_cierres (
  id               uuid primary key default gen_random_uuid(),
  mes              text not null unique check (mes ~ '^\d{4}-\d{2}$'),
  estado           text not null check (estado in ('CERRADO','ABIERTO')),
  fecha            date not null default current_date,
  por              text,
  resumen          jsonb,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists compras (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha_solicitud  date,
  rubro            text not null,
  cantidad         numeric(14,3),
  destino          text,
  solicitante      text,
  obs_bodega       text,
  proveedor1       text, precio1 numeric,
  proveedor2       text, precio2 numeric,
  proveedor3       text, precio3 numeric,
  estado           text not null default 'Pendiente',
  fecha_recibido   date,
  observacion      text,
  costo_aprox      numeric,
  gasto_aprox      numeric,
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists herramientas_prestamos (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  herramienta      text not null,
  tecnico          text not null,
  estado           text not null default 'PENDIENTE',
  comentario       text,
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists perdidas_insumos (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  fecha            date not null default current_date,
  unidad           text,
  solicitante      text,
  chofer           text,
  acta             text,
  correo           text,
  insumo           text not null,
  coordinador      text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists cambios_componentes (
  id               uuid primary key default gen_random_uuid(),
  id_kardex        text unique,
  movil            text not null,
  sistema          text not null,
  fecha            date,
  km               numeric(14,3),
  detalle          text,
  nota             text,
  origen           text not null default 'Manual',
  estado           text check (estado in ('DESCARTADO')),
  movimientos      uuid[] not null default '{}',
  kardex_registro  text,
  importacion_id   uuid references importaciones_kardex(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- Km recorridos por día y por móvil (reporte de odómetro de Hunter). km = {"DP37": 44, …}
create table if not exists recorrido_hunter (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null unique,
  km               jsonb not null default '{}'::jsonb,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

create table if not exists planes_preventivos (
  id               uuid primary key default gen_random_uuid(),
  semana           date not null,
  items            jsonb not null default '[]'::jsonb,
  por              text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

-- Parámetros generales del pronóstico (los intervalos están en sistemas_preventivos).
create table if not exists parametros_preventivos (
  id               boolean primary key default true check (id),
  ventana_dias     integer not null default 60,
  tope_dias        integer not null default 365,
  proximo_dias     integer not null default 30,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
insert into parametros_preventivos (id) values (true) on conflict do nothing;
alter table cambios_componentes alter column km type numeric(14,3);
alter table planes_preventivos drop constraint if exists planes_preventivos_semana_key;
create unique index if not exists planes_semana_viva on planes_preventivos (semana) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos
do $$
declare t text;
begin
  foreach t in array array['inv_tomas','inv_toma_lineas','inv_conteos_mes','inv_cierres','compras','herramientas_prestamos',
                           'perdidas_insumos','cambios_componentes','recorrido_hunter','planes_preventivos','parametros_preventivos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''bodega'')))', t);
    execute format('grant select on %I to authenticated', t);
  end loop;
  -- Se escriben directamente (bodega): conteo mensual, compras, herramientas, pérdidas, cambios y planes.
  foreach t in array array['inv_conteos_mes','compras','herramientas_prestamos','perdidas_insumos','cambios_componentes','planes_preventivos'] loop
    execute format('create policy crear on %I for insert to authenticated with check ((select tiene_permiso(''bodega'')))', t);
    execute format('create policy modificar on %I for update to authenticated using ((select tiene_permiso(''bodega'')))', t);
    execute format('grant insert, update on %I to authenticated', t);
  end loop;
end $$;
-- Parámetros del pronóstico: los cambia el maestro (como los intervalos de Maestros).
create policy modificar on parametros_preventivos for update to authenticated using (es_maestro());
grant update on parametros_preventivos to authenticated;
-- Los conteos y los cierres solo se escriben con las funciones de abajo.
revoke insert, update on inv_tomas, inv_toma_lineas, inv_cierres, recorrido_hunter from authenticated;
-- El resumen del cierre lo leen todos los de bodega; la base completa de la tabla también.

-- ------------------------------------------------- Mes cerrado
create or replace function mes_cerrado(p_fecha date) returns boolean
language sql stable security definer set search_path = public as $$
  select p_fecha is not null and exists (select 1 from inv_cierres where mes = to_char(p_fecha, 'YYYY-MM') and estado = 'CERRADO')
$$;
create or replace function _permitido(p text) returns boolean
language sql stable as $$ select coalesce(current_setting('taller.' || p, true), '') = 'si' $$;

-- Movimientos: la versión final de la regla (la de 013/014 queda reemplazada).
create or replace function desde_ot() returns boolean
language sql stable as $$ select coalesce(current_setting('taller.desde_ot', true), '') = 'si' $$;

create or replace function tg_movimiento_inventario() returns trigger
language plpgsql as $$
begin
  if importando() then return new; end if;
  -- Mes cerrado: no se registra, cambia ni anula nada con fecha de ese mes
  if not _permitido('cierre') then
    if mes_cerrado(new.fecha) or (tg_op = 'UPDATE' and mes_cerrado(old.fecha) and
       (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado)) then
      raise exception 'El mes % está CERRADO. Para registrar o corregir ahí, reabra el mes en Inventarios → Comparación mensual.', to_char(coalesce(new.fecha, old.fecha), 'YYYY-MM');
    end if;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'kardex' and new.anulado = old.anulado then
    new.origen := old.origen;
  end if;
  if tg_op = 'UPDATE' and old.origen = 'ot' and not desde_ot() then
    if new.articulo_id is distinct from old.articulo_id or new.entrada is distinct from old.entrada
       or new.salida is distinct from old.salida or new.orden_trabajo_id is distinct from old.orden_trabajo_id
       or new.anulado is distinct from old.anulado or new.fecha is distinct from old.fecha or new.origen is distinct from old.origen then
      raise exception 'Este movimiento es un despacho a la OT %: corríjalo desde la OT (segmento Repuestos).', coalesce(old.ot_referencia, '');
    end if;
  end if;
  if tg_op = 'INSERT' and new.origen = 'ot' and not desde_ot() then
    raise exception 'Los despachos a una OT se registran desde la OT.';
  end if;
  if new.entrada > 0 and new.salida > 0 then raise exception 'Ponga entrada o salida, no las dos.'; end if;
  if not (new.entrada > 0 or new.salida > 0) then raise exception 'Falta la cantidad.'; end if;
  if new.salida > 0 and new.orden_trabajo_id is null and new.ajuste is null
     and coalesce(trim(new.ot_referencia), '') = '' and coalesce(trim(new.observacion), '') = '' then
    raise exception 'Una salida sin OT necesita el motivo (escríbalo en Observaciones).';
  end if;
  if new.ajuste is not null and tg_op = 'INSERT' and not _permitido('ajuste') then
    raise exception 'Los ajustes de saldo solo los generan los conteos y el cierre de mes.';
  end if;
  if tg_op = 'UPDATE' and old.ajuste is not null and not _permitido('ajuste')
     and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado) then
    raise exception 'Este movimiento es un ajuste de saldo aprobado: se corrige con la clave de aprobación.';
  end if;
  if (select tipo from articulos where id = new.articulo_id) is null then
    raise exception 'El artículo no existe.';
  end if;
  new.movil := nullif(upper(trim(new.movil)), '');
  if new.vehiculo_id is null and new.movil is not null then
    select id into new.vehiculo_id from vehiculos where clave_movil(codigo) = clave_movil(new.movil) limit 1;
  end if;
  return new;
end $$;

-- Conteo mensual: no se cambia en un mes cerrado
create or replace function tg_conteo_mes() returns trigger
language plpgsql as $$
begin
  if not importando() and not _permitido('cierre')
     and exists (select 1 from inv_cierres where mes = new.mes and estado = 'CERRADO') then
    raise exception 'El mes % está CERRADO: sus conteos están bloqueados.', new.mes;
  end if;
  return new;
end $$;
drop trigger if exists t3_conteo_mes on inv_conteos_mes;
create trigger t3_conteo_mes before insert or update on inv_conteos_mes for each row execute function tg_conteo_mes();

-- Corregir un ajuste aprobado: pide la clave (la app la verifica y llama a esta función).
create or replace function autorizar_ajuste(p_clave text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  return true;
end $$;
create or replace function corregir_ajuste(p_id uuid, p_clave text, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  perform set_config('taller.ajuste', 'si', true);
  update movimientos_inventario set
    entrada = coalesce(_num(p->>'entrada'), entrada), salida = coalesce(_num(p->>'salida'), salida),
    observacion = coalesce(p->>'observacion', observacion),
    anulado = coalesce((p->>'anulado')::boolean, anulado), anulado_motivo = coalesce(p->>'anulado_motivo', anulado_motivo)
   where id = p_id and ajuste is not null;
end $$;

-- ------------------------------------------------- Hojas de conteo
create or replace function _nombre_usuario() returns text
language sql stable security definer set search_path = public as $$ select nombre_completo from usuarios where id = usuario_actual() $$;

create or replace function _saldo_articulo(p_art uuid, p_hasta date default null, p_sin_ajuste_mes text default null) returns numeric
language sql stable security definer set search_path = public as $$
  select round(coalesce((select sum(conteo_fisico) from saldo_inicial where articulo_id = p_art and not anulado), 0)
             + coalesce((select sum(entrada - salida) from movimientos_inventario
                          where articulo_id = p_art and not anulado and (p_hasta is null or fecha <= p_hasta)
                            and (p_sin_ajuste_mes is null or ajuste_mes is distinct from p_sin_ajuste_mes)), 0), 3)
$$;

create or replace function crear_toma(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega crea conteos.'; end if;
  insert into inv_tomas (fecha, nombre, responsable, ciego, creado_por_texto)
  values (coalesce(_fecha(p->>'fecha'), current_date), coalesce(nullif(trim(p->>'nombre'), ''), 'Conteo'),
          coalesce(nullif(trim(p->>'responsable'), ''), _nombre_usuario()), coalesce((p->>'ciego')::boolean, true), _nombre_usuario())
  returning id into v_id;
  insert into inv_toma_lineas (toma_id, articulo_id)
  select v_id, x::uuid from jsonb_array_elements_text(coalesce(p->'articulos', '[]'::jsonb)) x
  on conflict do nothing;
  return v_id;
end $$;

create or replace function agregar_linea_toma(p_toma uuid, p_articulo uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega cuenta.'; end if;
  if (select estado from inv_tomas where id = p_toma) <> 'EN CONTEO' then raise exception 'El conteo ya no está abierto.'; end if;
  insert into inv_toma_lineas (toma_id, articulo_id) values (p_toma, p_articulo) on conflict do nothing;
end $$;

-- Registra lo contado. El saldo del kardex se guarda en ese momento (como el kardex).
create or replace function registrar_conteo_toma(p_linea uuid, p_fisico numeric, p_obs text) returns void
language plpgsql security definer set search_path = public as $$
declare l inv_toma_lineas;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega cuenta.'; end if;
  select * into l from inv_toma_lineas where id = p_linea;
  if (select estado from inv_tomas where id = l.toma_id) <> 'EN CONTEO' then raise exception 'El conteo ya no está abierto.'; end if;
  update inv_toma_lineas set fisico = p_fisico,
         calculado = case when p_fisico is null then null else _saldo_articulo(articulo_id) end,
         fecha_conteo = case when p_fisico is null then null else (now() at time zone 'America/Guayaquil')::date end,
         contado_por = case when p_fisico is null then null else _nombre_usuario() end,
         observacion = nullif(trim(p_obs), '')
   where id = p_linea;
end $$;

create or replace function cambiar_estado_toma(p_toma uuid, p_estado text) returns void
language plpgsql security definer set search_path = public as $$
declare t inv_tomas;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega maneja conteos.'; end if;
  select * into t from inv_tomas where id = p_toma;
  if t.estado in ('APROBADO','ANULADO') then raise exception 'El conteo ya está %.', lower(t.estado); end if;
  if p_estado = 'POR APROBAR' then
    if not exists (select 1 from inv_toma_lineas where toma_id = p_toma and fisico is not null) then raise exception 'No hay nada contado.'; end if;
    update inv_tomas set estado = 'POR APROBAR', enviado_por = _nombre_usuario(), enviado_fecha = current_date where id = p_toma;
  elsif p_estado = 'EN CONTEO' then
    update inv_tomas set estado = 'EN CONTEO' where id = p_toma;
  elsif p_estado = 'ANULADO' then
    update inv_tomas set estado = 'ANULADO' where id = p_toma;
  else raise exception 'Estado no válido.'; end if;
end $$;

-- Aprueba con la clave: genera los ajustes CONTEO de las diferencias aprobadas.
create or replace function aprobar_toma(p_toma uuid, p_clave text, p_rechazadas uuid[] default '{}') returns integer
language plpgsql security definer set search_path = public as $$
declare t inv_tomas; l record; v_mov uuid; d numeric; n int := 0;
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  select * into t from inv_tomas where id = p_toma;
  if t.estado <> 'POR APROBAR' then raise exception 'El conteo no está por aprobar.'; end if;
  if exists (select 1 from inv_toma_lineas where toma_id = p_toma and fisico is not null and round(fisico - coalesce(calculado, 0), 3) <> 0
               and not (id = any(p_rechazadas)) and mes_cerrado(coalesce(fecha_conteo, t.fecha))) then
    raise exception 'Hay ajustes que caen en un mes cerrado. Reabra el mes primero.';
  end if;
  perform set_config('taller.ajuste', 'si', true);
  for l in select tl.*, a.nombre from inv_toma_lineas tl join articulos a on a.id = tl.articulo_id
            where tl.toma_id = p_toma and tl.fisico is not null and round(tl.fisico - coalesce(tl.calculado, 0), 3) <> 0 loop
    if l.id = any(p_rechazadas) then
      update inv_toma_lineas set ajuste = 'RECHAZADO' where id = l.id; continue;
    end if;
    d := round(l.fisico - coalesce(l.calculado, 0), 3);
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, ajuste, ajuste_toma, observacion, origen)
    values (coalesce(l.fecha_conteo, t.fecha), l.articulo_id, greatest(d, 0), greatest(-d, 0), 'AJUSTE CONTEO', 'CONTEO', p_toma::text,
            'Ajuste por conteo “' || t.nombre || '”' || coalesce(' — ' || l.observacion, '') || ' · aprobado por ' || coalesce(_nombre_usuario(), ''), 'manual')
    returning id into v_mov;
    update inv_toma_lineas set ajuste = 'AJUSTADO', movimiento_id = v_mov where id = l.id;
    n := n + 1;
  end loop;
  update inv_tomas set estado = 'APROBADO', aprobado_por = _nombre_usuario(), aprobado_fecha = current_date, n_ajustes = n where id = p_toma;
  return n;
end $$;

-- ------------------------------------------------- Comparación mensual, kardex del sistema y cierre
-- Carga de saldos y costos del sistema contable (archivo del kardex del sistema o pegado).
-- p: {mes, corte, fuente, filas:[{cod, saldo, costo, nombre}], costos, saldos, crear, ceros, limitar}
create or replace function cargar_saldos_sistema(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_mes text := p->>'mes'; r record; v_art articulos; v_costo numeric; c numeric; n_cost int := 0; n_sal int := 0; n_new int := 0;
        revisar jsonb := '[]'::jsonb; vistos uuid[] := '{}'; v_recalc int := 0; limitar boolean := coalesce((p->>'limitar')::boolean, true);
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega carga el kardex del sistema.'; end if;
  if v_mes !~ '^\d{4}-\d{2}$' then raise exception 'Mes no válido.'; end if;
  if (p->>'saldos')::boolean and exists (select 1 from inv_cierres where mes = v_mes and estado = 'CERRADO') then
    raise exception 'El mes % está CERRADO.', v_mes;
  end if;
  if (p->>'costos')::boolean and not tiene_permiso('ver_costos') then raise exception 'Actualizar costos requiere el permiso Ver costos.'; end if;
  for r in select upper(trim(x->>'cod')) as cod, _num(x->>'saldo') as saldo, _num(x->>'costo') as costo, x->>'nombre' as nombre
             from jsonb_array_elements(coalesce(p->'filas', '[]'::jsonb)) x where coalesce(trim(x->>'cod'), '') <> '' loop
    select * into v_art from articulos where upper(codigo) = r.cod and not anulado limit 1;
    if v_art.id is null then
      if not coalesce((p->>'crear')::boolean, false) then continue; end if;
      insert into articulos (codigo, nombre, tipo, fecha_creacion, origen)
      values (r.cod, upper(coalesce(nullif(trim(r.nombre), ''), r.cod)), 'CONTABLE', current_date, 'Kardex del sistema ' || coalesce(p->>'corte', v_mes))
      returning * into v_art;
      insert into articulos_costos (articulo_id, costo, costo_fuente) values (v_art.id, greatest(coalesce(r.costo, 0), 0), 'Sistema ' || coalesce(p->>'corte', ''));
      n_new := n_new + 1;
    end if;
    vistos := vistos || v_art.id;
    if coalesce((p->>'costos')::boolean, false) and v_art.tipo = 'CONTABLE' and coalesce(r.costo, 0) <> 0 then
      select costo into v_costo from articulos_costos where articulo_id = v_art.id;
      c := r.costo;
      if abs(coalesce(v_costo, 0) - c) > 0.000001 then
        if c > 0 and (not limitar or coalesce(v_costo, 0) <= 0 or (c / v_costo between 0.2 and 5)) then
          insert into articulos_costos (articulo_id, costo, costo_fuente, costo_revisar) values (v_art.id, c, 'Sistema ' || coalesce(p->>'corte', ''), null)
          on conflict (articulo_id) do update set costo = excluded.costo, costo_fuente = excluded.costo_fuente, costo_revisar = null;
          n_cost := n_cost + 1;
        else
          insert into articulos_costos (articulo_id, costo, costo_revisar) values (v_art.id, 0, 'Sistema: $' || round(c, 2) || ' (no aplicado)')
          on conflict (articulo_id) do update set costo_revisar = excluded.costo_revisar;
          revisar := revisar || jsonb_build_object('codigo', v_art.codigo, 'nombre', v_art.nombre, 'kardex', v_costo, 'sistema', c);
        end if;
      end if;
    end if;
    if coalesce((p->>'saldos')::boolean, false) and r.saldo is not null then
      insert into inv_conteos_mes (mes, articulo_id, saldo_sistema) values (v_mes, v_art.id, r.saldo)
      on conflict (mes, articulo_id) do update set saldo_sistema = excluded.saldo_sistema;
      n_sal := n_sal + 1;
    end if;
  end loop;
  -- Contables que no vienen en el reporte → saldo sistema 0
  if coalesce((p->>'saldos')::boolean, false) and coalesce((p->>'ceros')::boolean, true) then
    insert into inv_conteos_mes (mes, articulo_id, saldo_sistema)
    select v_mes, a.id, 0 from articulos a where a.tipo = 'CONTABLE' and not a.anulado and not (a.id = any(vistos))
    on conflict (mes, articulo_id) do update set saldo_sistema = 0 where inv_conteos_mes.saldo_sistema is distinct from 0;
  end if;
  -- Repuestos de las OT de ese mes: se recalculan con el costo nuevo (si el mes no está cerrado)
  if coalesce((p->>'costos')::boolean, false) and not exists (select 1 from inv_cierres where mes = v_mes and estado = 'CERRADO') then
    update ot_repuestos orp set costo_unitario = ac.costo
      from movimientos_inventario mv, articulos ar, articulos_costos ac
     where mv.id = orp.movimiento_id and ar.id = orp.articulo_id and ac.articulo_id = orp.articulo_id and ar.tipo = 'CONTABLE'
       and to_char(mv.fecha, 'YYYY-MM') = v_mes and not orp.anulado and orp.costo_unitario is distinct from ac.costo;
    get diagnostics v_recalc = row_count;
  end if;
  return jsonb_build_object('costos', n_cost, 'saldos', n_sal, 'nuevos', n_new, 'revisar', revisar, 'ot_recalculadas', v_recalc);
end $$;

-- Ajusta el kardex al conteo físico del mes (reemplaza los ajustes anteriores de ese mes).
create or replace function ajustar_kardex_mes(p_mes text, p_clave text) returns integer
language plpgsql security definer set search_path = public as $$
declare v_fin date := (to_date(p_mes || '-01', 'YYYY-MM-DD') + interval '1 month - 1 day')::date; r record; d numeric; n int := 0;
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  if exists (select 1 from inv_cierres where mes = p_mes and estado = 'CERRADO') then raise exception 'El mes % está CERRADO.', p_mes; end if;
  perform set_config('taller.ajuste', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Reemplazado por un nuevo ajuste al físico de ' || p_mes
   where ajuste_mes = p_mes and not anulado;
  for r in select c.*, a.nombre from inv_conteos_mes c join articulos a on a.id = c.articulo_id where c.mes = p_mes and c.fisico is not null and not a.anulado loop
    d := round(r.fisico - _saldo_articulo(r.articulo_id, v_fin, p_mes), 3);
    continue when d = 0;
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, ajuste_mes, ajuste, observacion, origen)
    values (v_fin, r.articulo_id, greatest(d, 0), greatest(-d, 0), 'AJUSTE CIERRE ' || p_mes, p_mes, 'CIERRE',
            'Ajuste por conteo físico cierre ' || p_mes || coalesce(' — ' || r.observacion, ''), 'manual');
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function cerrar_mes(p_mes text, p_clave text, p_resumen jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  insert into inv_cierres (mes, estado, fecha, por, resumen) values (p_mes, 'CERRADO', current_date, _nombre_usuario(), p_resumen)
  on conflict (mes) do update set estado = 'CERRADO', fecha = current_date, por = _nombre_usuario(), resumen = excluded.resumen;
end $$;

create or replace function reabrir_mes(p_mes text, p_clave text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not verificar_clave_aprobacion(p_clave) then raise exception 'Clave de aprobación incorrecta.'; end if;
  update inv_cierres set estado = 'ABIERTO', por = _nombre_usuario() where mes = p_mes;
end $$;

-- Las funciones de bodega de la OT no despachan en un mes cerrado (la salida lleva la fecha de hoy):
-- lo controla la regla de movimientos.

-- ------------------------------------------------- Km de Hunter
-- p: {dias:[{f:'2026-11-01', km:{'DP37':44,…}}], nuevos:[{codigo, placa, nombre}]}
create or replace function cargar_recorrido(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare d jsonb; n int := 0; v jsonb; v_tipo uuid; n_veh int := 0;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega carga los km de Hunter.'; end if;
  for v in select * from jsonb_array_elements(coalesce(p->'nuevos', '[]'::jsonb)) loop
    continue when exists (select 1 from vehiculos where clave_movil(codigo) = clave_movil(v->>'codigo'));
    select id into v_tipo from tipos_vehiculo where upper(v->>'codigo') like prefijo_codigo || '%' order by length(prefijo_codigo) desc limit 1;
    if v_tipo is null then select id into v_tipo from tipos_vehiculo where prefijo_codigo = 'DP'; end if;
    insert into vehiculos (codigo, placa, tipo_vehiculo_id, estado, estado_desde, nombre_hunter, observaciones)
    values (upper(v->>'codigo'), case when not exists (select 1 from vehiculos where placa = upper(v->>'placa')) then nullif(upper(v->>'placa'), '') end,
            v_tipo, 'activo', current_date, v->>'nombre', 'Agregado desde el reporte de Hunter');
    n_veh := n_veh + 1;
  end loop;
  for d in select * from jsonb_array_elements(coalesce(p->'dias', '[]'::jsonb)) loop
    insert into recorrido_hunter (fecha, km) values ((d->>'f')::date, coalesce(d->'km', '{}'::jsonb))
    on conflict (fecha) do update set km = recorrido_hunter.km || excluded.km;
    n := n + 1;
  end loop;
  return jsonb_build_object('dias', n, 'vehiculos', n_veh);
end $$;

-- ------------------------------------------------- Del kardex importado a las tablas
-- Pasa compras, herramientas, pérdidas, conteos, cierres, cambios, recorrido, planes y hojas de conteo
-- desde kardex_importado. Se llama al final de cada importación (y una vez al instalar este archivo).
create or replace function aplicar_kardex_importado(p_importacion uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  perform set_config('taller.importando', 'si', true);

  insert into compras (id_kardex, fecha_solicitud, rubro, cantidad, destino, solicitante, obs_bodega, proveedor1, precio1, proveedor2, precio2,
                       proveedor3, precio3, estado, fecha_recibido, observacion, costo_aprox, gasto_aprox, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, _fecha(d->>'fsol'), coalesce(nullif(d->>'rubro', ''), '(sin rubro)'), _num(d->>'cant'), d->>'dp', d->>'solicitante', d->>'obsBod',
         d->>'p1', _num(d->>'pp1'), d->>'p2', _num(d->>'pp2'), d->>'p3', _num(d->>'pp3'), coalesce(nullif(d->>'status', ''), 'Pendiente'),
         _fecha(d->>'frec'), d->>'obs', _num(d->>'costo'), _num(d->>'gasto'), d->>'by', k.importacion_id, k.eliminado,
         case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'compras' and (k.datos ? 'rubro' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha_solicitud = excluded.fecha_solicitud, rubro = excluded.rubro, cantidad = excluded.cantidad,
    destino = excluded.destino, solicitante = excluded.solicitante, obs_bodega = excluded.obs_bodega, proveedor1 = excluded.proveedor1,
    precio1 = excluded.precio1, proveedor2 = excluded.proveedor2, precio2 = excluded.precio2, proveedor3 = excluded.proveedor3,
    precio3 = excluded.precio3, estado = excluded.estado, fecha_recibido = excluded.fecha_recibido, observacion = excluded.observacion,
    costo_aprox = excluded.costo_aprox, gasto_aprox = excluded.gasto_aprox, kardex_registro = excluded.kardex_registro,
    importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into herramientas_prestamos (id_kardex, fecha, herramienta, tecnico, estado, comentario, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), coalesce(nullif(d->>'herr', ''), '(sin dato)'), coalesce(nullif(d->>'tecnico', ''), '(sin dato)'),
         coalesce(nullif(d->>'estado', ''), 'PENDIENTE'), d->>'coment', d->>'by', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'herr' and (k.datos ? 'herr' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, herramienta = excluded.herramienta, tecnico = excluded.tecnico, estado = excluded.estado,
    comentario = excluded.comentario, kardex_registro = excluded.kardex_registro, importacion_id = excluded.importacion_id,
    anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into perdidas_insumos (id_kardex, fecha, unidad, solicitante, chofer, acta, correo, insumo, coordinador, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), d->>'unidad', d->>'solicitante', d->>'chofer', d->>'acta', d->>'correo',
         coalesce(nullif(d->>'insumo', ''), '(sin dato)'), d->>'coord', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'perdidas' and (k.datos ? 'insumo' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, unidad = excluded.unidad, solicitante = excluded.solicitante, chofer = excluded.chofer,
    acta = excluded.acta, correo = excluded.correo, insumo = excluded.insumo, coordinador = excluded.coordinador,
    importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  -- Conteos mensuales (saldo sistema, físico, criterio, observación)
  insert into inv_conteos_mes (id_kardex, mes, articulo_id, saldo_sistema, fisico, criterio, observacion, importacion_id)
  select k.id_kardex, d->>'mes', a.id, _num(d->>'sist'), _num(d->>'fis'), nullif(d->>'crit', ''), nullif(d->>'obs', ''), k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x join articulos a on a.id_kardex = k.datos->>'itemId'
   where k.coleccion = 'conteos' and not k.eliminado and (d->>'mes') ~ '^\d{4}-\d{2}$' and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (mes, articulo_id) do update set id_kardex = excluded.id_kardex, saldo_sistema = excluded.saldo_sistema, fisico = excluded.fisico,
    criterio = excluded.criterio, observacion = excluded.observacion, importacion_id = excluded.importacion_id;

  insert into inv_cierres (mes, estado, fecha, por, resumen)
  select coalesce(d->>'mes', k.id_kardex), coalesce(nullif(d->>'estado', ''), 'CERRADO'), coalesce(_fecha(d->>'fecha'), current_date), d->>'by', d->'resumen'
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'cierres' and not k.eliminado and coalesce(d->>'mes', k.id_kardex) ~ '^\d{4}-\d{2}$' and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (mes) do update set estado = excluded.estado, fecha = excluded.fecha, por = excluded.por, resumen = excluded.resumen;

  insert into cambios_componentes (id_kardex, movil, sistema, fecha, km, detalle, nota, origen, estado, movimientos, kardex_registro, importacion_id, anulado, anulado_motivo)
  select k.id_kardex, upper(coalesce(nullif(d->>'movil', ''), '?')), coalesce(nullif(d->>'sis', ''), 'aceite'), _fecha(d->>'fecha'), _num(d->>'km'),
         nullif(d->>'det', ''), nullif(d->>'nota', ''), coalesce(nullif(d->>'origen', ''), 'Manual'), nullif(d->>'estado', ''),
         coalesce((select array_agg(m.id) from jsonb_array_elements_text(case when jsonb_typeof(d->'movIds') = 'array' then d->'movIds' else '[]'::jsonb end) mi
                     join movimientos_inventario m on m.id_kardex = mi), '{}'),
         d->>'by', k.importacion_id, k.eliminado, case when k.eliminado then 'Eliminado en el kardex' end
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'cambios' and (k.datos ? 'movil' or k.eliminado)
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set movil = excluded.movil, sistema = excluded.sistema, fecha = excluded.fecha, km = excluded.km,
    detalle = excluded.detalle, nota = excluded.nota, origen = excluded.origen, estado = excluded.estado, movimientos = excluded.movimientos,
    kardex_registro = excluded.kardex_registro, importacion_id = excluded.importacion_id, anulado = excluded.anulado, anulado_motivo = excluded.anulado_motivo;

  insert into recorrido_hunter (fecha, km)
  select _fecha(coalesce(d->>'fecha', k.id_kardex)), coalesce(d->'km', '{}'::jsonb)
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'recorrido' and not k.eliminado and _fecha(coalesce(d->>'fecha', k.id_kardex)) is not null and jsonb_typeof(d->'km') = 'object'
     and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (fecha) do update set km = excluded.km;

  insert into planes_preventivos (semana, items, por)
  select _fecha(k.id_kardex), coalesce(d->'items', '[]'::jsonb), d->>'by'
    from kardex_importado k cross join lateral (select k.datos d) x
   where k.coleccion = 'planes' and not k.eliminado and _fecha(k.id_kardex) is not null and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (semana) where not anulado do update set items = excluded.items;

  insert into inv_tomas (id_kardex, fecha, nombre, responsable, estado, ciego, creado_por_texto, enviado_por, enviado_fecha, aprobado_por, aprobado_fecha, n_ajustes, importacion_id)
  select k.id_kardex, coalesce(_fecha(d->>'fecha'), current_date), coalesce(nullif(d->>'nombre', ''), 'Conteo'), d->>'resp',
         case when d->>'estado' in ('EN CONTEO','POR APROBAR','APROBADO','ANULADO') then d->>'estado' else 'EN CONTEO' end,
         coalesce((d->>'ciego')::boolean, true), d->>'creadoPor', d->>'enviadoPor', _fecha(d->>'enviado'), d->>'aprobadoPor',
         _fecha(d->>'aprobadoFecha'), _num(d->>'nAjustes')::int, k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x where k.coleccion = 'tomas' and not k.eliminado and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (id_kardex) do update set fecha = excluded.fecha, nombre = excluded.nombre, responsable = excluded.responsable, estado = excluded.estado,
    ciego = excluded.ciego, enviado_por = excluded.enviado_por, enviado_fecha = excluded.enviado_fecha, aprobado_por = excluded.aprobado_por,
    aprobado_fecha = excluded.aprobado_fecha, n_ajustes = excluded.n_ajustes, importacion_id = excluded.importacion_id;

  insert into inv_toma_lineas (id_kardex, toma_id, articulo_id, fisico, calculado, fecha_conteo, contado_por, observacion, ajuste, movimiento_id, importacion_id)
  select k.id_kardex, t.id, a.id, _num(d->>'fis'), _num(d->>'calc'), _fecha(d->>'fechaConteo'), d->>'contadoPor', d->>'obs',
         case when d->>'ajuste' in ('AJUSTADO','RECHAZADO') then d->>'ajuste' end,
         (select m.id from movimientos_inventario m where m.id_kardex = d->>'movId'), k.importacion_id
    from kardex_importado k cross join lateral (select k.datos d) x
    join inv_tomas t on t.id_kardex = k.datos->>'tomaId' join articulos a on a.id_kardex = k.datos->>'itemId'
   where k.coleccion = 'tomaLineas' and not k.eliminado and (p_importacion is null or k.importacion_id = p_importacion)
  on conflict (toma_id, articulo_id) do update set id_kardex = excluded.id_kardex, fisico = excluded.fisico, calculado = excluded.calculado,
    fecha_conteo = excluded.fecha_conteo, contado_por = excluded.contado_por, observacion = excluded.observacion, ajuste = excluded.ajuste,
    movimiento_id = excluded.movimiento_id, importacion_id = excluded.importacion_id;

  -- Lo importado antes que ya no viene en el archivo queda anulado
  if p_importacion is not null then
    update compras set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update herramientas_prestamos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update perdidas_insumos set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
    update cambios_componentes set anulado = true, anulado_motivo = 'Ya no está en el archivo del kardex'
     where id_kardex is not null and not anulado and importacion_id is distinct from p_importacion;
  end if;

  -- Parámetros del pronóstico guardados en el kardex (listas.prev), si los hubiera
  select datos->'prev' into v from kardex_importado where coleccion = 'listas' and id_kardex = 'listas';
  if v is not null and jsonb_typeof(v) = 'object' then
    update parametros_preventivos set ventana_dias = coalesce(_num(v->>'ventana')::int, ventana_dias),
           tope_dias = coalesce(_num(v->>'tope')::int, tope_dias), proximo_dias = coalesce(_num(v->>'prox')::int, proximo_dias);
  end if;

  return jsonb_build_object(
    'compras', (select count(*) from compras where not anulado), 'herramientas', (select count(*) from herramientas_prestamos where not anulado),
    'perdidas', (select count(*) from perdidas_insumos where not anulado), 'conteos_mes', (select count(*) from inv_conteos_mes),
    'cambios', (select count(*) from cambios_componentes where not anulado), 'dias_hunter', (select count(*) from recorrido_hunter),
    'hojas_conteo', (select count(*) from inv_tomas));
end $$;

-- La importación llama a aplicar_kardex_importado al final.
do $$
declare src text;
begin
  select pg_get_functiondef('importar_kardex_finalizar(uuid,jsonb)'::regprocedure) into src;
  if position('aplicar_kardex_importado' in src) = 0 then  -- base con la versión anterior de 013
    src := replace(src, '  update importaciones_kardex
     set estado = case when v_n = v_ok then ''completa'' else ''con diferencias'' end,',
      '  v := v || jsonb_build_object(''kardex_3c'', aplicar_kardex_importado(p_importacion));
  update importaciones_kardex
     set estado = case when v_n = v_ok then ''completa'' else ''con diferencias'' end,');
    execute src;
  end if;
end $$;

-- Lo que ya estaba importado pasa ahora a sus tablas.
select aplicar_kardex_importado(null);

-- ------------------------------------------------- Vistas de apoyo
drop view if exists v_conteo_lineas;
create view v_conteo_lineas as
select l.id, l.toma_id, l.articulo_id, a.codigo, a.nombre, a.tipo, l.fisico,
       -- a ciegas: mientras se cuenta no se muestra el saldo del kardex
       case when t.ciego and t.estado = 'EN CONTEO' then null else l.calculado end as calculado,
       l.fecha_conteo, l.contado_por, l.observacion, l.ajuste, l.movimiento_id, t.estado as estado_toma, t.ciego,
       case when (select tiene_permiso('ver_costos')) and a.tipo = 'CONTABLE' then c.costo end as costo
  from inv_toma_lineas l join inv_tomas t on t.id = l.toma_id join articulos a on a.id = l.articulo_id
  left join articulos_costos c on c.articulo_id = a.id
 where (select tiene_permiso('bodega'));
grant select on v_conteo_lineas to authenticated;
-- Los saldos calculados de las líneas solo por la vista (respeta el conteo a ciegas)
revoke select on inv_toma_lineas from authenticated;

grant execute on function mes_cerrado(date), crear_toma(jsonb), agregar_linea_toma(uuid, uuid), registrar_conteo_toma(uuid, numeric, text),
      cambiar_estado_toma(uuid, text), aprobar_toma(uuid, text, uuid[]), cargar_saldos_sistema(jsonb), ajustar_kardex_mes(text, text),
      cerrar_mes(text, text, jsonb), reabrir_mes(text, text), cargar_recorrido(jsonb), autorizar_ajuste(text), corregir_ajuste(uuid, text, jsonb) to authenticated;
revoke execute on function crear_toma(jsonb), agregar_linea_toma(uuid, uuid), registrar_conteo_toma(uuid, numeric, text),
       cambiar_estado_toma(uuid, text), aprobar_toma(uuid, text, uuid[]), cargar_saldos_sistema(jsonb), ajustar_kardex_mes(text, text),
       cerrar_mes(text, text, jsonb), reabrir_mes(text, text), cargar_recorrido(jsonb), aplicar_kardex_importado(uuid),
       autorizar_ajuste(text), corregir_ajuste(uuid, text, jsonb) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table inv_tomas is 'Hojas de conteo (conteo cíclico): EN CONTEO → POR APROBAR → APROBADO (genera ajustes CONTEO) o ANULADO.';
comment on column inv_tomas.ciego is 'Sí = quien cuenta no ve el saldo del kardex.';
comment on table inv_toma_lineas is 'Artículos de una hoja de conteo: físico contado, saldo del kardex al contar y resultado del ajuste.';
comment on table inv_conteos_mes is 'Comparación mensual: saldo del sistema contable y conteo físico por artículo y mes.';
comment on table inv_cierres is 'Cierre de mes del kardex. CERRADO bloquea movimientos y conteos con fecha de ese mes.';
comment on table compras is 'Solicitudes de compra de bodega con hasta 3 proveedores y precios.';
comment on table herramientas_prestamos is 'Préstamos de herramientas a técnicos (PENDIENTE / RECIBIDO).';
comment on table perdidas_insumos is 'Registro de pérdida de insumos por unidad y chofer.';
comment on table cambios_componentes is 'Cambios de componentes registrados a mano o confirmados desde el kardex (aceite, caja, embrague, frenos, llantas, radiador, inyección, baterías). DESCARTADO = despacho que no era cambio.';
comment on table recorrido_hunter is 'Km recorridos por día y por móvil, del reporte de odómetro de Hunter. Clave del móvil como en el kardex (DP37, DC1…).';
comment on table planes_preventivos is 'Plan semanal de cambios (vencidos y próximos de la semana) guardado el lunes.';
comment on table parametros_preventivos is 'Parámetros del pronóstico: ventana para el promedio de km/día, tope (bajo uso) y aviso de próximo.';

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 016_fase4_cierre.sql
set client_min_messages = warning;
-- =====================================================================
-- 016 · Fase 4 · Terceros, control de calidad, acta de entrega y cierre de la OT
--   - Segmento 7: trabajos de terceros con cotizaciones (cuadro comparativo),
--     aprobación (máx. N por semana y por monto: lo demás lo aprueba el maestro),
--     OC, salida, retorno, factura y garantía. Sin archivos adjuntos por ahora.
--   - Control de calidad por taller, aprobado por alguien distinto de los técnicos
--     de la OT. Si se rechaza, el trabajo vuelve a "en proceso" (reproceso).
--   - Acta de entrega con km de salida, combustible, chofer, checklist y firmas
--     (guardadas en la base, como imagen).
--   - Cierre de la OT con todas las condiciones; tiempo parado y tiempo por estado.
--   - Costos de la OT (solo ver_costos): repuestos, terceros y mano de obra interna,
--     separados por mecánica y soldadura.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Parámetros
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('limite_terceros_semana', '2', 'numero', 'Trabajos que se pueden enviar a talleres externos por semana (lunes a domingo). Desde el siguiente, solo los aprueba el maestro.')
on conflict (clave) do nothing;
update configuracion set descripcion = 'Cotizaciones de terceros con total hasta este valor las aprueba el supervisor; por encima, el maestro.'
 where clave = 'limite_aprobacion_jefe';
update configuracion set descripcion = '(Ya no se usa: el monto de aprobación es limite_aprobacion_jefe.)'
 where clave = 'monto_aprobacion_maestro';

create or replace function parametro_num(p_clave text, p_defecto numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select _num(valor) from configuracion where clave = p_clave), p_defecto)
$$;

-- ------------------------------------------------- Tablas
create table if not exists ot_terceros (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  numero_linea       integer not null,
  descripcion        text not null,
  taller             text not null check (taller in ('mecanica','soldadura')),
  trabajo_id         uuid references ot_trabajos(id),
  proveedor_id       uuid references proveedores(id),
  estado             text not null default 'cotizando' check (estado in ('cotizando','aprobado','en_taller','retornado','facturado')),
  cotizacion_id      uuid,
  monto_aprobado     numeric(12,2),
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  aprobado_nivel     text check (aprobado_nivel in ('supervisor','maestro')),
  oc_numero          text,
  fecha_salida       date,
  fecha_retorno      date,
  factura_numero     text,
  factura_valor      numeric(12,2),
  garantia_dias      integer,
  garantia_km        integer,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (orden_trabajo_id, numero_linea),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists ot_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  tercero_id         uuid not null references ot_terceros(id),
  proveedor_id       uuid not null references proveedores(id),
  subtotal           numeric(12,2) not null check (subtotal >= 0),
  iva_pct            numeric(5,2) not null default 15,
  total              numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  plazo_dias         integer,
  garantia           text,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);

create table if not exists ot_control_calidad (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  taller             text not null check (taller in ('mecanica','soldadura')),
  resultado          text not null check (resultado in ('aprobado','rechazado')),
  items              jsonb not null default '[]'::jsonb,
  observacion        text,
  trabajo_reabierto  uuid references ot_trabajos(id),
  motivo_rechazo     text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (resultado = 'aprobado' or coalesce(length(trim(motivo_rechazo)),0) > 0)
);

create table if not exists ot_actas_entrega (
  id                 uuid primary key default gen_random_uuid(),
  orden_trabajo_id   uuid not null references ordenes_trabajo(id),
  fecha_hora         timestamptz not null default now(),
  km_salida          numeric(10,1) not null,
  combustible        text not null check (combustible in ('E','1/4','1/2','3/4','F')),
  conductor_id       uuid references conductores(id),
  recibe_nombre      text not null,
  checklist          jsonb not null default '[]'::jsonb,
  observaciones      text,
  firma_recibe       text not null,
  firma_entrega      text not null,
  entregado_por      uuid references usuarios(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (firma_recibe like 'data:image/%' and firma_entrega like 'data:image/%')
);
create unique index if not exists ot_acta_viva on ot_actas_entrega (orden_trabajo_id) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Se escriben solo por las funciones; se leen por las vistas (los costos dependen de ver_costos)
do $$
declare t text;
begin
  foreach t in array array['ot_terceros','ot_cotizaciones','ot_control_calidad','ot_actas_entrega'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('revoke all on %I from authenticated, anon', t);
  end loop;
end $$;
-- El control de calidad y el acta los ve cualquier usuario activo (sin costos)
create policy leer on ot_control_calidad for select to authenticated using ((select rol_actual()) is not null);
create policy leer on ot_actas_entrega for select to authenticated using ((select rol_actual()) is not null);
grant select on ot_control_calidad, ot_actas_entrega to authenticated;

-- ------------------------------------------------- Terceros
create or replace function _ot_editable(p_ot uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor gestiona esta parte de la OT.'; end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
end $$;

-- Crea o corrige una línea de tercero. p: {id?, orden_trabajo_id, descripcion, taller, trabajo_id, proveedor_id, observacion}
create or replace function guardar_tercero(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_id uuid := nullif(p->>'id', '')::uuid; v_taller text; v_trab ot_trabajos;
begin
  if v_id is not null then select orden_trabajo_id into v_ot from ot_terceros where id = v_id; end if;
  perform _ot_editable(v_ot);
  if coalesce(trim(p->>'descripcion'), '') = '' then raise exception 'Describa el trabajo que se envía al taller externo.'; end if;
  v_taller := p->>'taller';
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  end if;
  if coalesce(v_taller, '') not in ('mecanica','soldadura') then raise exception 'Elija el taller al que se carga (mecánica o soldadura).'; end if;
  if v_id is null then
    perform pg_advisory_xact_lock(hashtext('ot_terceros' || v_ot::text));
    insert into ot_terceros (orden_trabajo_id, numero_linea, descripcion, taller, trabajo_id, proveedor_id, observacion)
    values (v_ot, coalesce((select max(numero_linea) from ot_terceros where orden_trabajo_id = v_ot), 0) + 1,
            trim(p->>'descripcion'), v_taller, v_trab.id, nullif(p->>'proveedor_id', '')::uuid, nullif(trim(p->>'observacion'), ''))
    returning id into v_id;
  else
    update ot_terceros set descripcion = trim(p->>'descripcion'), taller = v_taller, trabajo_id = v_trab.id,
           proveedor_id = coalesce(nullif(p->>'proveedor_id', '')::uuid, proveedor_id), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_id and not anulado;
  end if;
  return v_id;
end $$;

-- Cotización. p: {id?, tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, garantia, observacion}
create or replace function guardar_cotizacion(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros; v_id uuid := nullif(p->>'id', '')::uuid;
begin
  select * into v_ter from ot_terceros where id = coalesce((p->>'tercero_id')::uuid, (select tercero_id from ot_cotizaciones where id = v_id));
  if v_ter.id is null or v_ter.anulado then raise exception 'La línea de tercero no existe o está anulada.'; end if;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.estado <> 'cotizando' then raise exception 'La línea ya tiene una cotización aprobada.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor de la cotización.'; end if;
  if _num(p->>'subtotal') is null or _num(p->>'subtotal') < 0 then raise exception 'Escriba el subtotal de la cotización.'; end if;
  if v_id is null then
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, garantia, observacion)
    values (v_ter.id, (p->>'proveedor_id')::uuid, _num(p->>'subtotal'), coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)),
            _num(p->>'plazo_dias')::int, nullif(trim(p->>'garantia'), ''), nullif(trim(p->>'observacion'), ''))
    returning id into v_id;
  else
    update ot_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, subtotal = _num(p->>'subtotal'),
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), plazo_dias = _num(p->>'plazo_dias')::int,
           garantia = nullif(trim(p->>'garantia'), ''), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_id and not anulado;
  end if;
  return v_id;
end $$;

create or replace function anular_cotizacion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros;
begin
  select t.* into v_ter from ot_terceros t join ot_cotizaciones c on c.tercero_id = t.id where c.id = p_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.cotizacion_id = p_id then raise exception 'Es la cotización aprobada: anule la línea de tercero si ya no va.'; end if;
  update ot_cotizaciones set anulado = true, anulado_motivo = coalesce(nullif(trim(p_motivo), ''), 'Anulada') where id = p_id;
end $$;

-- Terceros aprobados en la semana (lunes a domingo) de una fecha
create or replace function terceros_aprobados_semana(p_fecha date default current_date) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::int from ot_terceros
   where not anulado and aprobado_en is not null
     and (aprobado_en at time zone 'America/Guayaquil')::date between date_trunc('week', p_fecha)::date and (date_trunc('week', p_fecha) + interval '6 days')::date
$$;

-- Aprueba una cotización: hasta el límite semanal y el monto, el supervisor; si no, solo el maestro.
create or replace function aprobar_cotizacion(p_cotizacion uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ot_cotizaciones; v_ter ot_terceros; v_sem int; v_lim_sem int; v_lim_monto numeric; v_nivel text;
begin
  select * into c from ot_cotizaciones where id = p_cotizacion and not anulado;
  if c.id is null then raise exception 'La cotización no existe o está anulada.'; end if;
  select * into v_ter from ot_terceros where id = c.tercero_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.anulado or v_ter.estado <> 'cotizando' then raise exception 'La línea ya no está cotizando.'; end if;
  v_sem := terceros_aprobados_semana((now() at time zone 'America/Guayaquil')::date);
  v_lim_sem := parametro_num('limite_terceros_semana', 2)::int;
  v_lim_monto := parametro_num('limite_aprobacion_jefe', 300);
  v_nivel := case when es_maestro() then 'maestro' else 'supervisor' end;
  if not es_maestro() then
    if v_sem >= v_lim_sem then
      raise exception 'Esta semana ya se aprobaron % trabajos a talleres externos (límite %). Desde el siguiente, solo los aprueba el maestro.', v_sem, v_lim_sem;
    end if;
    if c.total > v_lim_monto then
      raise exception 'La cotización ($%) supera el monto que aprueba el supervisor ($%): la aprueba el maestro.', c.total, v_lim_monto;
    end if;
  end if;
  update ot_terceros set estado = 'aprobado', cotizacion_id = c.id, proveedor_id = c.proveedor_id, monto_aprobado = c.total,
         aprobado_por = usuario_actual(), aprobado_en = now(), aprobado_nivel = v_nivel
   where id = v_ter.id;
  return jsonb_build_object('semana', v_sem + 1, 'limite', v_lim_sem, 'nivel', v_nivel);
end $$;

-- Seguimiento: OC, salida, retorno, factura y garantía. El estado avanza solo.
create or replace function seguimiento_tercero(p_id uuid, p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros; v_estado text;
begin
  select * into v_ter from ot_terceros where id = p_id;
  if v_ter.id is null or v_ter.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if v_ter.estado = 'cotizando' then raise exception 'Primero apruebe una cotización.'; end if;
  if _fecha(p->>'fecha_retorno') is not null and _fecha(p->>'fecha_salida') is null then raise exception 'Falta la fecha de salida.'; end if;
  if _fecha(p->>'fecha_retorno') < _fecha(p->>'fecha_salida') then raise exception 'La fecha de retorno no puede ser antes de la salida.'; end if;
  v_estado := case when nullif(trim(p->>'factura_numero'), '') is not null and _num(p->>'factura_valor') is not null then 'facturado'
                   when _fecha(p->>'fecha_retorno') is not null then 'retornado'
                   when _fecha(p->>'fecha_salida') is not null then 'en_taller' else 'aprobado' end;
  update ot_terceros set oc_numero = nullif(trim(p->>'oc_numero'), ''), fecha_salida = _fecha(p->>'fecha_salida'),
         fecha_retorno = _fecha(p->>'fecha_retorno'), factura_numero = nullif(trim(p->>'factura_numero'), ''),
         factura_valor = _num(p->>'factura_valor'), garantia_dias = _num(p->>'garantia_dias')::int, garantia_km = _num(p->>'garantia_km')::int,
         observacion = coalesce(nullif(trim(p->>'observacion'), ''), observacion), estado = v_estado
   where id = p_id;
  return v_estado;
end $$;

create or replace function anular_tercero(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_ter ot_terceros;
begin
  select * into v_ter from ot_terceros where id = p_id;
  perform _ot_editable(v_ter.orden_trabajo_id);
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  update ot_terceros set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- ------------------------------------------------- Control de calidad
-- p: {orden_trabajo_id, taller, resultado, items:[{item, ok, obs}], observacion, trabajo_id (si rechaza), motivo}
create or replace function registrar_control_calidad(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_taller text := p->>'taller'; v_res text := p->>'resultado'; v_id uuid; v_trab ot_trabajos;
begin
  perform _ot_editable(v_ot);
  if v_taller not in ('mecanica','soldadura') then raise exception 'Taller no válido.'; end if;
  if v_res not in ('aprobado','rechazado') then raise exception 'Elija si aprueba o rechaza.'; end if;
  -- Lo aprueba alguien distinto de los técnicos de la OT
  if tecnico_actual() is not null and exists (
       select 1 from ot_trabajo_tecnicos tt join ot_trabajos t on t.id = tt.trabajo_id
        where t.orden_trabajo_id = v_ot and not t.anulado and not tt.anulado and tt.tecnico_id = tecnico_actual()) then
    raise exception 'El control de calidad lo hace un usuario distinto de los técnicos que trabajaron en la OT.';
  end if;
  if not exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = v_taller and estado <> 'no_realizado') then
    raise exception 'La OT no tiene trabajos de % para revisar.', case v_taller when 'mecanica' then 'mecánica' else 'soldadura' end;
  end if;
  if v_res = 'aprobado' then
    if exists (select 1 from ot_trabajos where orden_trabajo_id = v_ot and not anulado and taller = v_taller and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos de este taller pendientes o en proceso: termínelos antes del control de calidad.';
    end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) x where (x->>'ok')::boolean is distinct from true) then
      raise exception 'Hay puntos del checklist sin OK: no se puede aprobar.';
    end if;
  else
    if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el motivo del rechazo.'; end if;
    if nullif(p->>'trabajo_id', '') is not null then
      select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado and taller = v_taller;
      if v_trab.id is null then raise exception 'El trabajo no pertenece a este taller de la OT.'; end if;
      update ot_trabajos set estado = 'en_proceso',
             observacion = concat_ws(' · ', observacion, 'Reproceso por control de calidad: ' || trim(p->>'motivo'))
       where id = v_trab.id;
    end if;
  end if;
  -- Un nuevo control reemplaza al anterior del mismo taller
  update ot_control_calidad set anulado = true, anulado_motivo = 'Reemplazado por un nuevo control'
   where orden_trabajo_id = v_ot and taller = v_taller and not anulado;
  insert into ot_control_calidad (orden_trabajo_id, taller, resultado, items, observacion, trabajo_reabierto, motivo_rechazo)
  values (v_ot, v_taller, v_res, coalesce(p->'items', '[]'::jsonb), nullif(trim(p->>'observacion'), ''), v_trab.id, nullif(trim(p->>'motivo'), ''))
  returning id into v_id;
  return v_id;
end $$;

-- Un trabajo que vuelve a abrirse invalida el control aprobado de su taller
create or replace function tg_trabajo_invalida_qc() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.estado in ('pendiente','en_proceso') and old.estado is distinct from new.estado then
    update ot_control_calidad set anulado = true, anulado_motivo = 'Se reabrió un trabajo del taller'
     where orden_trabajo_id = new.orden_trabajo_id and taller = new.taller and resultado = 'aprobado' and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t4_invalida_qc on ot_trabajos;
create trigger t4_invalida_qc after update of estado on ot_trabajos for each row execute function tg_trabajo_invalida_qc();

-- ------------------------------------------------- Acta de entrega
-- p: {orden_trabajo_id, km_salida, combustible, conductor_id, recibe_nombre, checklist, observaciones, firma_recibe, firma_entrega}
create or replace function registrar_acta_entrega(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_id uuid; v_km numeric := _num(p->>'km_salida');
begin
  select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
  perform _ot_editable(v_ot.id);
  if v_ot.vehiculo_id is null then raise exception 'Esta OT no tiene vehículo (fabricación): no lleva acta de entrega.'; end if;
  if v_km is null then raise exception 'Escriba el km de salida.'; end if;
  if v_km < v_ot.lectura then raise exception 'El km de salida (%) no puede ser menor al de ingreso (%).', v_km, v_ot.lectura; end if;
  if coalesce(p->>'combustible', '') not in ('E','1/4','1/2','3/4','F') then raise exception 'Marque el nivel de combustible.'; end if;
  if coalesce(trim(p->>'recibe_nombre'), '') = '' then raise exception 'Escriba quién recibe el vehículo.'; end if;
  if coalesce(p->>'firma_recibe', '') not like 'data:image/%' or coalesce(p->>'firma_entrega', '') not like 'data:image/%' then
    raise exception 'Faltan las firmas de quien recibe y de quien entrega.';
  end if;
  update ot_actas_entrega set anulado = true, anulado_motivo = 'Reemplazada por una nueva acta' where orden_trabajo_id = v_ot.id and not anulado;
  insert into ot_actas_entrega (orden_trabajo_id, km_salida, combustible, conductor_id, recibe_nombre, checklist, observaciones, firma_recibe, firma_entrega, entregado_por)
  values (v_ot.id, v_km, p->>'combustible', nullif(p->>'conductor_id', '')::uuid, trim(p->>'recibe_nombre'), coalesce(p->'checklist', '[]'::jsonb),
          nullif(trim(p->>'observaciones'), ''), p->>'firma_recibe', p->>'firma_entrega', usuario_actual())
  returning id into v_id;
  -- El km de salida actualiza la lectura del vehículo
  update vehiculos set lectura_actual = v_km, lectura_actual_fecha = now() where id = v_ot.vehiculo_id and coalesce(lectura_actual, 0) < v_km;
  return v_id;
end $$;

-- ------------------------------------------------- Condiciones de cierre
create or replace function condiciones_cierre_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with o as (select * from ordenes_trabajo where id = p_ot),
  t as (select taller, count(*) filter (where estado in ('pendiente','en_proceso')) as abiertos, count(*) filter (where estado <> 'no_realizado') as hechos
          from ot_trabajos where orden_trabajo_id = p_ot and not anulado group by taller)
  select jsonb_build_array(
    jsonb_build_object('k', 'trabajos', 'n', 'Trabajos terminados o no realizados', 'ok', coalesce((select sum(abiertos) from t), 0) = 0),
    jsonb_build_object('k', 'chofer', 'n', 'Solicitud del chofer resuelta', 'ok', not exists (select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente')),
    jsonb_build_object('k', 'algo', 'n', 'Al menos un trabajo o una inspección', 'ok', exists (select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado) or exists (select 1 from ot_inspecciones where orden_trabajo_id = p_ot and not anulado)),
    jsonb_build_object('k', 'terceros', 'n', 'Terceros retornados, facturados o anulados', 'ok', not exists (select 1 from ot_terceros where orden_trabajo_id = p_ot and not anulado and estado in ('cotizando','aprobado','en_taller'))),
    jsonb_build_object('k', 'qc_mecanica', 'n', 'Control de calidad de mecánica aprobado', 'aplica', coalesce((select hechos from t where taller = 'mecanica'), 0) > 0,
      'ok', coalesce((select hechos from t where taller = 'mecanica'), 0) = 0 or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'mecanica' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'qc_soldadura', 'n', 'Control de calidad de soldadura aprobado', 'aplica', coalesce((select hechos from t where taller = 'soldadura'), 0) > 0,
      'ok', coalesce((select hechos from t where taller = 'soldadura'), 0) = 0 or exists (select 1 from ot_control_calidad where orden_trabajo_id = p_ot and taller = 'soldadura' and resultado = 'aprobado' and not anulado)),
    jsonb_build_object('k', 'acta', 'n', 'Acta de entrega firmada', 'aplica', (select vehiculo_id is not null from o),
      'ok', (select vehiculo_id is null from o) or exists (select 1 from ot_actas_entrega where orden_trabajo_id = p_ot and not anulado))
  )
$$;

-- cambiar_estado_ot: al cerrar exige todas las condiciones de la Fase 4
create or replace function cambiar_estado_ot(p_ot uuid, p_estado text, p_comentario text default null)
returns void language plpgsql set search_path = public as $$
declare v_ot ordenes_trabajo; v_falta text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor puede cambiar el estado de la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot for update;
  if not found then raise exception 'OT no encontrada.'; end if;
  if v_ot.anulado then raise exception 'La OT está anulada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT ya está cerrada.'; end if;
  if p_estado = v_ot.estado then return; end if;
  if v_ot.formato = 'segmentos' then
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado in ('pendiente','en_proceso')) then
      raise exception 'Hay trabajos pendientes o en proceso. Márquelos como terminados o no realizados antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from ot_solicitudes where orden_trabajo_id = p_ot and not anulado and estado = 'pendiente') then
      raise exception 'Hay líneas de la solicitud del chofer sin resolver (atendida, no realizada o descartada).';
    end if;
    if p_estado = 'entregado' then
      select string_agg(x->>'n', '; ') into v_falta from jsonb_array_elements(condiciones_cierre_ot(p_ot)) x where not (x->>'ok')::boolean;
      if v_falta is not null then raise exception 'Para cerrar la OT falta: %.', v_falta; end if;
    end if;
  else
    if p_estado in ('listo_entrega','entregado') and exists (
         select 1 from lineas_trabajo where orden_trabajo_id = p_ot and not anulado and estado <> 'terminada') then
      raise exception 'Hay trabajos sin terminar. Termínelos o anúlelos antes de pasar a "%".',
        case when p_estado = 'entregado' then 'Entregado / cerrado' else 'Listo para entrega' end;
    end if;
  end if;
  if p_estado = 'entregado' then
    update ordenes_trabajo set
       estado = 'entregado', fecha_cierre = now(),
       horas_parado = round((extract(epoch from (now() - fecha_apertura)) / 3600)::numeric, 1),
       total_horas_internas = case when formato = 'segmentos'
         then (select coalesce(sum(horas_estandar),0) from ot_trabajos where orden_trabajo_id = p_ot and not anulado and estado = 'terminado')
         else (select coalesce(sum(h.horas),0) from registros_horas h join lineas_trabajo l on l.id = h.linea_trabajo_id
                where l.orden_trabajo_id = p_ot and not h.anulado and not l.anulado) end
     where id = p_ot;
  else
    update ordenes_trabajo set estado = p_estado where id = p_ot;
  end if;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, usuario_id, comentario)
  values (p_ot, v_ot.estado, p_estado, usuario_actual(), p_comentario);
end $$;

-- Horas en cada estado (del historial)
create or replace function tiempos_estado_ot(p_ot uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with ev as (
    -- Cada cambio de estado; si la OT no tiene historial, su estado desde la apertura
    select fecha_hora as desde, estado_nuevo as estado from historial_estados_ot where orden_trabajo_id = p_ot
    union all
    select o.fecha_apertura, o.estado from ordenes_trabajo o
     where o.id = p_ot and not exists (select 1 from historial_estados_ot where orden_trabajo_id = p_ot)
  ), h as (
    select estado, desde, lead(desde) over (order by desde) as hasta from ev
  )
  select coalesce(jsonb_agg(jsonb_build_object('estado', estado, 'horas', horas) order by orden), '[]'::jsonb)
    from (select estado, min(desde) as orden,
                 round(sum(extract(epoch from (coalesce(hasta, case when estado = 'entregado' then desde else now() end) - desde)) / 3600)::numeric, 1) as horas
            from h group by estado) z
$$;

-- ------------------------------------------------- Vistas
drop view if exists v_ot_terceros;
create view v_ot_terceros as
select t.id, t.orden_trabajo_id, t.numero_linea, t.descripcion, t.taller, t.trabajo_id, tr.numero_linea as trabajo_linea, tr.intervencion_nombre as trabajo_intervencion,
       t.proveedor_id, p.nombre as proveedor, t.estado, t.cotizacion_id, t.aprobado_en, t.aprobado_nivel, ua.nombre_completo as aprobado_por,
       t.oc_numero, t.fecha_salida, t.fecha_retorno, t.factura_numero, t.garantia_dias, t.garantia_km, t.observacion,
       t.anulado, t.anulado_motivo, t.creado_en,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then t.monto_aprobado end as monto_aprobado,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then t.factura_valor end as factura_valor,
       case when (select tiene_permiso('ver_costos')) or (select tiene_permiso('operar_ot')) then
         coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'proveedor_id', c.proveedor_id, 'proveedor', pc.nombre, 'subtotal', c.subtotal, 'iva_pct', c.iva_pct,
                     'total', c.total, 'plazo_dias', c.plazo_dias, 'garantia', c.garantia, 'observacion', c.observacion) order by c.total)
                     from ot_cotizaciones c join proveedores pc on pc.id = c.proveedor_id where c.tercero_id = t.id and not c.anulado), '[]'::jsonb)
         else '[]'::jsonb end as cotizaciones
  from ot_terceros t
  left join proveedores p on p.id = t.proveedor_id
  left join ot_trabajos tr on tr.id = t.trabajo_id
  left join usuarios ua on ua.id = t.aprobado_por
 where (select rol_actual()) is not null;

-- Costos de la OT (solo ver_costos)
drop view if exists v_ot_costos;
create view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, coalesce(r.sol, 0) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0), 2) as total
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (
    select round(sum(case when t.taller = 'mecanica' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as mec,
           round(sum(case when t.taller = 'soldadura' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as sol
      from ot_terceros t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(case when tr.taller = 'mecanica' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as mec,
           round(sum(case when tr.taller = 'soldadura' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as sol,
           round(sum(case when tf.tarifa_hora is null then tt.horas else 0 end), 2) as sin_tarifa
      from ot_trabajos tr join ot_trabajo_tecnicos tt on tt.trabajo_id = tr.id and not tt.anulado
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tr.orden_trabajo_id = o.id and not tr.anulado and tr.estado <> 'no_realizado') mo on true
 where (select tiene_permiso('ver_costos'));

grant select on v_ot_terceros, v_ot_costos to authenticated;
grant execute on function guardar_tercero(jsonb), guardar_cotizacion(jsonb), anular_cotizacion(uuid, text), aprobar_cotizacion(uuid),
      seguimiento_tercero(uuid, jsonb), anular_tercero(uuid, text), registrar_control_calidad(jsonb), registrar_acta_entrega(jsonb),
      condiciones_cierre_ot(uuid), tiempos_estado_ot(uuid), terceros_aprobados_semana(date), parametro_num(text, numeric) to authenticated;
revoke execute on function guardar_tercero(jsonb), guardar_cotizacion(jsonb), anular_cotizacion(uuid, text), aprobar_cotizacion(uuid),
       seguimiento_tercero(uuid, jsonb), anular_tercero(uuid, text), registrar_control_calidad(jsonb), registrar_acta_entrega(jsonb),
       condiciones_cierre_ot(uuid), tiempos_estado_ot(uuid), terceros_aprobados_semana(date), _ot_editable(uuid) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table ot_terceros is 'Segmento 7: trabajos enviados a talleres externos. Estados: cotizando → aprobado → en_taller → retornado → facturado.';
comment on column ot_terceros.aprobado_nivel is 'supervisor | maestro. Pasado el límite semanal o el monto, solo aprueba el maestro.';
comment on table ot_cotizaciones is 'Cotizaciones de cada trabajo de tercero (cuadro comparativo).';
comment on table ot_control_calidad is 'Control de calidad por taller (checklist de Maestros → Listas). Lo hace un usuario distinto de los técnicos de la OT.';
comment on table ot_actas_entrega is 'Acta de entrega del vehículo: km de salida, combustible, quién recibe, checklist y firmas (imágenes guardadas en la base).';

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 017_fase5_personal.sql
set client_min_messages = warning;
-- =====================================================================
-- 017 · Fase 5 · Gestión de personal
--   - Turnos (lunes a viernes 9:00–18:00, nocturno 20:00–05:00, sábado en dos
--     grupos, domingo 9:00–15:00), editables en Maestros. Cada técnico tiene su
--     turno base de lunes a viernes; sábado y domingo se marca quién trabaja.
--   - Feriados: se trabaja y se devuelve con un día libre entre semana.
--   - Asistencia diaria, novedades, vacaciones / días libres / permisos /
--     licencias (solicitados por el técnico o registrados ya aprobados).
--   - Saldos: vacaciones (15 días calendario por año) y días libres a favor
--     (feriados trabajados). Utilización = horas estándar ÷ horas presentes.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Catálogos
create table if not exists turnos (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  hora_inicio      time not null,
  hora_fin         time not null,
  descanso_min     integer not null default 0 check (descanso_min >= 0),
  dias             integer[] not null default '{1,2,3,4,5}',   -- 1 = lunes … 7 = domingo
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
-- Horas de un turno (si termina al día siguiente, cruza la medianoche)
create or replace function horas_turno(p_inicio time, p_fin time, p_descanso int default 0) returns numeric
language sql immutable as $$
  select round(((extract(epoch from (p_fin - p_inicio)) / 3600 + case when p_fin <= p_inicio then 24 else 0 end) - coalesce(p_descanso, 0) / 60.0)::numeric, 2)
$$;

insert into turnos (nombre, hora_inicio, hora_fin, dias, orden) values
 ('Lunes a viernes', '09:00', '18:00', '{1,2,3,4,5}', 1),
 ('Nocturno', '20:00', '05:00', '{1,2,3,4,5}', 2),
 ('Sábado · grupo mañana', '09:00', '13:00', '{6}', 3),
 ('Sábado · grupo mediodía', '12:00', '18:00', '{6}', 4),
 ('Domingo', '09:00', '15:00', '{7}', 5)
on conflict (nombre) do nothing;

create table if not exists feriados (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null unique,
  nombre           text not null,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);

alter table tecnicos add column if not exists turno_id uuid references turnos(id);
alter table tecnicos add column if not exists saldo_vacaciones_inicial numeric(6,2);
alter table tecnicos add column if not exists saldo_vacaciones_fecha date;
alter table tecnicos add column if not exists saldo_libres_inicial numeric(6,2);
update tecnicos set turno_id = (select id from turnos where nombre = 'Lunes a viernes') where turno_id is null;

-- ------------------------------------------------- Registros
create table if not exists asistencia (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  estado           text not null check (estado in ('presente','atraso','falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado')),
  turno_id         uuid references turnos(id),
  hora_entrada     time,
  hora_salida      time,
  horas_descuento  numeric(5,2) not null default 0 check (horas_descuento >= 0),
  horas_presentes  numeric(5,2) not null default 0,
  feriado          boolean not null default false,
  comentario       text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (fecha, tecnico_id)
);

create table if not exists novedades_personal (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  tipo             text not null,
  horas            numeric(5,2),
  comentario       text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists ausencias (
  id               uuid primary key default gen_random_uuid(),
  tecnico_id       uuid not null references tecnicos(id),
  tipo             text not null check (tipo in ('vacaciones','dia_libre','permiso','licencia_medica')),
  desde            date not null,
  hasta            date not null,
  dias             numeric(6,2) not null,
  motivo           text,
  estado           text not null default 'solicitado' check (estado in ('solicitado','aprobado','rechazado')),
  origen           text not null default 'tecnico' check (origen in ('tecnico','supervisor')),
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  comentario_resolucion text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (hasta >= desde),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists ausencias_fechas on ausencias (desde, hasta) where not anulado;

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos (RLS)
alter table turnos enable row level security;
alter table feriados enable row level security;
alter table asistencia enable row level security;
alter table novedades_personal enable row level security;
alter table ausencias enable row level security;
do $$
declare t text;
begin
  foreach t in array array['turnos','feriados','asistencia','novedades_personal','ausencias'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('drop policy if exists crear on %I', t);
    execute format('drop policy if exists modificar on %I', t);
  end loop;
end $$;
-- Turnos y feriados: los ven todos; los cambia el maestro
create policy leer on turnos for select to authenticated using ((select rol_actual()) is not null);
create policy crear on turnos for insert to authenticated with check (es_maestro());
create policy modificar on turnos for update to authenticated using (es_maestro());
create policy leer on feriados for select to authenticated using ((select rol_actual()) is not null);
create policy crear on feriados for insert to authenticated with check (es_maestro());
create policy modificar on feriados for update to authenticated using (es_maestro());
-- Asistencia, novedades y ausencias: gestión de personal ve todo; el técnico solo lo suyo
create policy leer on asistencia for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
create policy leer on novedades_personal for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
create policy crear on novedades_personal for insert to authenticated with check ((select tiene_permiso('gestion_personal')));
create policy modificar on novedades_personal for update to authenticated using ((select tiene_permiso('gestion_personal')));
create policy leer on ausencias for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
grant select, insert, update on turnos, feriados, novedades_personal to authenticated;
grant select on asistencia, ausencias to authenticated;
revoke insert, update on asistencia, ausencias from authenticated;
revoke delete, truncate on turnos, feriados, asistencia, novedades_personal, ausencias from authenticated, anon;

-- ------------------------------------------------- Ausencias (vacaciones, días libres, permisos, licencias)
-- p: {tecnico_id?, tipo, desde, hasta, motivo}. El técnico solicita para sí (queda "solicitado");
-- gestión de personal registra para cualquiera (queda "aprobado").
create or replace function registrar_ausencia(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_tec uuid; v_desde date := _fecha(p->>'desde'); v_hasta date := coalesce(_fecha(p->>'hasta'), _fecha(p->>'desde')); v_id uuid; v_gp boolean := tiene_permiso('gestion_personal'); v_dias numeric;
begin
  v_tec := coalesce(nullif(p->>'tecnico_id', '')::uuid, tecnico_actual());
  if v_tec is null then raise exception 'Elija el técnico.'; end if;
  if not v_gp and v_tec is distinct from tecnico_actual() then raise exception 'Solo puede solicitar para usted mismo.'; end if;
  if coalesce(p->>'tipo', '') not in ('vacaciones','dia_libre','permiso','licencia_medica') then raise exception 'Elija el tipo (vacaciones, día libre, permiso o licencia médica).'; end if;
  if v_desde is null then raise exception 'Elija la fecha de inicio.'; end if;
  if v_hasta < v_desde then raise exception 'La fecha final no puede ser antes de la inicial.'; end if;
  if exists (select 1 from ausencias where tecnico_id = v_tec and not anulado and estado <> 'rechazado' and daterange(desde, hasta, '[]') && daterange(v_desde, v_hasta, '[]')) then
    raise exception 'Ya hay una solicitud o ausencia en esas fechas.';
  end if;
  v_dias := (v_hasta - v_desde) + 1;   -- días calendario
  insert into ausencias (tecnico_id, tipo, desde, hasta, dias, motivo, estado, origen, resuelto_por, resuelto_en)
  values (v_tec, p->>'tipo', v_desde, v_hasta, v_dias, nullif(trim(p->>'motivo'), ''),
          case when v_gp and coalesce((p->>'solicitud')::boolean, false) = false then 'aprobado' else 'solicitado' end,
          case when v_gp and v_tec is distinct from tecnico_actual() then 'supervisor' else 'tecnico' end,
          case when v_gp then usuario_actual() end, case when v_gp then now() end)
  returning id into v_id;
  return v_id;
end $$;

create or replace function resolver_ausencia(p_id uuid, p_aprobar boolean, p_comentario text) returns void
language plpgsql security definer set search_path = public as $$
declare a ausencias;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo el supervisor o el maestro aprueban solicitudes.'; end if;
  select * into a from ausencias where id = p_id;
  if a.id is null or a.anulado then raise exception 'La solicitud no existe o está anulada.'; end if;
  if a.estado <> 'solicitado' then raise exception 'La solicitud ya fue resuelta.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo del rechazo.'; end if;
  update ausencias set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, resuelto_por = usuario_actual(), resuelto_en = now(),
         comentario_resolucion = nullif(trim(p_comentario), '') where id = p_id;
end $$;

create or replace function anular_ausencia(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare a ausencias;
begin
  select * into a from ausencias where id = p_id;
  if a.id is null then raise exception 'No existe.'; end if;
  -- El técnico puede retirar su propia solicitud mientras está pendiente
  if not tiene_permiso('gestion_personal') and not (a.tecnico_id = tecnico_actual() and a.estado = 'solicitado') then
    raise exception 'No puede anular esta ausencia.';
  end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update ausencias set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- ------------------------------------------------- Asistencia
-- Guarda la asistencia de un día. filas: [{tecnico_id, estado, turno_id, hora_entrada, hora_salida, horas_descuento, comentario}]
create or replace function guardar_asistencia(p_fecha date, p_filas jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare f jsonb; n int := 0; v_turno turnos; v_horas numeric; v_estado text; v_ent time; v_sal time; v_desc numeric; v_fer boolean;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo el supervisor registra la asistencia.'; end if;
  if p_fecha is null then raise exception 'Falta la fecha.'; end if;
  if p_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'No se registra asistencia de días futuros.'; end if;
  v_fer := exists (select 1 from feriados where fecha = p_fecha and activo);
  for f in select * from jsonb_array_elements(coalesce(p_filas, '[]'::jsonb)) loop
    v_estado := f->>'estado';
    if v_estado not in ('presente','atraso','falta','permiso','dia_libre','vacaciones','licencia_medica','no_programado') then
      raise exception 'Estado no válido: %', v_estado;
    end if;
    select * into v_turno from turnos where id = nullif(f->>'turno_id', '')::uuid;
    v_ent := nullif(f->>'hora_entrada', '')::time; v_sal := nullif(f->>'hora_salida', '')::time;
    v_desc := coalesce(_num(f->>'horas_descuento'), 0);
    if v_estado in ('presente','atraso','permiso') then
      if v_ent is not null and v_sal is not null then v_horas := horas_turno(v_ent, v_sal, coalesce(v_turno.descanso_min, 0));
      elsif v_turno.id is not null then v_horas := horas_turno(v_turno.hora_inicio, v_turno.hora_fin, v_turno.descanso_min);
      else v_horas := coalesce((select jornada_horas from tecnicos where id = (f->>'tecnico_id')::uuid), 8); end if;
      v_horas := greatest(v_horas - v_desc, 0);
    else
      v_horas := 0;
    end if;
    insert into asistencia (fecha, tecnico_id, estado, turno_id, hora_entrada, hora_salida, horas_descuento, horas_presentes, feriado, comentario)
    values (p_fecha, (f->>'tecnico_id')::uuid, v_estado, v_turno.id, v_ent, v_sal, v_desc, v_horas, v_fer, nullif(trim(f->>'comentario'), ''))
    on conflict (fecha, tecnico_id) do update set estado = excluded.estado, turno_id = excluded.turno_id, hora_entrada = excluded.hora_entrada,
      hora_salida = excluded.hora_salida, horas_descuento = excluded.horas_descuento, horas_presentes = excluded.horas_presentes,
      feriado = excluded.feriado, comentario = excluded.comentario;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ------------------------------------------------- Saldos y utilización
-- Vacaciones: saldo inicial (a su fecha) + 15 días por año desde esa fecha (o desde el ingreso) − vacaciones aprobadas.
-- Días libres a favor: saldo inicial + feriados trabajados − días libres aprobados.
create or replace view v_saldos_personal as
select t.id as tecnico_id, t.codigo, t.nombres, t.especialidad, t.fecha_ingreso, t.saldo_vacaciones_inicial, t.saldo_vacaciones_fecha,
       round(coalesce(t.saldo_vacaciones_inicial, 0)
             + parametro_num('dias_vacaciones_anuales', 15) / 365.0
               * greatest(current_date - coalesce(t.saldo_vacaciones_fecha, t.fecha_ingreso, current_date), 0), 2) as vacaciones_ganadas,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado' and a.tipo = 'vacaciones'
                  and a.desde >= coalesce(t.saldo_vacaciones_fecha, t.fecha_ingreso, '1900-01-01'::date)), 0) as vacaciones_tomadas,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'solicitado' and a.tipo = 'vacaciones'), 0) as vacaciones_pendientes,
       coalesce(t.saldo_libres_inicial, 0)
         + (select count(*) from asistencia s where s.tecnico_id = t.id and s.feriado and s.estado in ('presente','atraso')) as libres_ganados,
       coalesce((select sum(a.dias) from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado' and a.tipo = 'dia_libre'), 0) as libres_tomados
  from tecnicos t
 where t.activo and ((select tiene_permiso('gestion_personal')) or t.id = (select tecnico_actual()));

create or replace function utilizacion_personal(p_desde date, p_hasta date) returns table (
  tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric,
  dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, t.especialidad,
         coalesce(a.hp, 0), coalesce(e.he, 0),
         case when coalesce(a.hp, 0) > 0 then round(coalesce(e.he, 0) / a.hp * 100, 1) end,
         coalesce(a.dp, 0), coalesce(a.fa, 0), coalesce(a.at, 0), coalesce(i.mins, 0)
    from tecnicos t
    left join lateral (select sum(horas_presentes) hp, count(*) filter (where estado in ('presente','atraso','permiso')) dp,
                              count(*) filter (where estado = 'falta') fa, count(*) filter (where estado = 'atraso') at
                         from asistencia where tecnico_id = t.id and fecha between p_desde and p_hasta) a on true
    left join lateral (select sum(tt.horas) he from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
                        where tt.tecnico_id = t.id and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                          and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) e on true
    left join lateral (select sum(im.minutos) mins from ot_imprevistos im
                        where im.tecnico_id = t.id and not im.anulado and im.estado = 'aprobado'
                          and (im.creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) i on true
   where t.activo and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$$;

-- Calendario: por día, quién está ausente (ausencias aprobadas o solicitadas y asistencia) y alerta por taller.
create or replace function calendario_personal(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with dias as (select d::date as fecha from generate_series(p_desde, p_hasta, interval '1 day') d),
  aus as (
    select d.fecha, t.id as tecnico_id, t.codigo, t.nombres, t.especialidad, a.tipo, a.estado
      from dias d join ausencias a on not a.anulado and a.estado <> 'rechazado' and d.fecha between a.desde and a.hasta
      join tecnicos t on t.id = a.tecnico_id
     where tiene_permiso('gestion_personal') or a.tecnico_id = tecnico_actual()
    union
    select s.fecha, t.id, t.codigo, t.nombres, t.especialidad, s.estado, 'asistencia'
      from asistencia s join tecnicos t on t.id = s.tecnico_id
     where s.fecha between p_desde and p_hasta and s.estado in ('falta','permiso','dia_libre','vacaciones','licencia_medica')
       and (tiene_permiso('gestion_personal') or s.tecnico_id = tecnico_actual())
  )
  select jsonb_build_object(
    'max_ausentes', parametro_num('max_ausentes_por_taller', 2),
    'feriados', coalesce((select jsonb_agg(jsonb_build_object('fecha', fecha, 'nombre', nombre)) from feriados where activo and fecha between p_desde and p_hasta), '[]'::jsonb),
    'ausencias', coalesce((select jsonb_agg(to_jsonb(x)) from (select distinct on (fecha, tecnico_id) * from aus order by fecha, tecnico_id, (estado = 'asistencia') desc) x), '[]'::jsonb))
$$;

grant execute on function horas_turno(time, time, int), registrar_ausencia(jsonb), resolver_ausencia(uuid, boolean, text), anular_ausencia(uuid, text),
      guardar_asistencia(date, jsonb), utilizacion_personal(date, date), calendario_personal(date, date) to authenticated;
revoke execute on function registrar_ausencia(jsonb), resolver_ausencia(uuid, boolean, text), anular_ausencia(uuid, text),
       guardar_asistencia(date, jsonb), utilizacion_personal(date, date), calendario_personal(date, date) from public, anon;
grant select on v_saldos_personal to authenticated;

-- ------------------------------------------------- Diccionario de datos
comment on table turnos is 'Turnos de trabajo: hora de inicio y fin (si termina antes de empezar, cruza la medianoche), descanso y días de la semana (1 = lunes … 7 = domingo).';
comment on column tecnicos.turno_id is 'Turno base de lunes a viernes (diurno o nocturno). Sábado y domingo se marca en la asistencia del día.';
comment on column tecnicos.saldo_vacaciones_inicial is 'Días de vacaciones pendientes a la fecha de arranque (saldo_vacaciones_fecha). Desde ahí el sistema suma 15 días por año y resta lo tomado.';
comment on column tecnicos.saldo_libres_inicial is 'Días libres a favor (feriados trabajados) a la fecha de arranque.';
comment on table feriados is 'Feriados: el taller trabaja y se devuelve con un día libre entre semana (suma al saldo de días libres de quien trabajó).';
comment on table asistencia is 'Asistencia diaria por técnico. horas_presentes = horas del turno o de entrada/salida, menos el descuento por atraso o permiso.';
comment on table novedades_personal is 'Novedades de la jornada (tipo de Maestros → Listas: permiso, capacitación, calamidad, llamado de atención, reconocimiento…).';
comment on table ausencias is 'Vacaciones, días libres, permisos y licencias médicas: solicitados por el técnico (pendientes) o registrados por el supervisor (aprobados). Días calendario.';

notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 018_fase6_tableros.sql
set client_min_messages = warning;
-- =====================================================================
-- 018 · Fase 6 · Tableros y reportes, portal del técnico y contactos
--   - Producción estándar e historial del técnico (diario, semanal, 24 a 23).
--   - Tablero del taller: OT abiertas y atrasadas, vehículo parado, no
--     realizados, % de hallazgos, retrabajo y cumplimiento de fecha.
--   - Mecánica: costo por km (centros de costo marcados) y preventivos.
--   - Soldadura: gasto por causa, zona y edad; unidades problema; fabricar o comprar.
--   - Clientes: insumos y trabajos por unidad rentada (conciliación y cobro).
--   - Directorio de contactos con disponibilidad del día.
--   Nuevo: fecha de compromiso de la OT y costo de la pieza nueva por elemento.
-- Se puede ejecutar más de una vez.
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('dias_objetivo_ot', '3', 'numero', 'Si la OT no tiene fecha de compromiso, se espera entregarla en estos días desde la apertura (para OT atrasadas y cumplimiento).'),
 ('meses_fabricar_comprar', '12', 'numero', 'Fabricar o comprar: meses de gasto de reparación que se suman por unidad y elemento.')
on conflict (clave) do nothing;

-- ------------------------------------------------- Campos nuevos
alter table ordenes_trabajo add column if not exists fecha_compromiso date;
alter table elementos add column if not exists costo_pieza_nueva numeric(12,2) check (costo_pieza_nueva is null or costo_pieza_nueva >= 0);
comment on column ordenes_trabajo.fecha_compromiso is 'Fecha prometida de entrega. Si está vacía se usa apertura + dias_objetivo_ot. Sirve para OT atrasadas y cumplimiento de fecha.';
comment on column elementos.costo_pieza_nueva is 'Costo de fabricar o comprar la pieza nueva. Si reparar la unidad cuesta más que umbral_renovado_pct de esto, conviene pieza nueva.';

create or replace function compromiso_ot(o ordenes_trabajo) returns date
language sql stable set search_path = public as $$
  select coalesce(o.fecha_compromiso, ((o.fecha_apertura at time zone 'America/Guayaquil')::date + parametro_num('dias_objetivo_ot', 3)::int))
$$;

create or replace function fijar_fecha_compromiso(p_ot uuid, p_fecha date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor fija la fecha de compromiso.'; end if;
  if exists (select 1 from ordenes_trabajo where id = p_ot and (estado = 'entregado' or anulado)) then raise exception 'La OT ya está cerrada.'; end if;
  if p_fecha is not null and p_fecha < (select (fecha_apertura at time zone 'America/Guayaquil')::date from ordenes_trabajo where id = p_ot) then
    raise exception 'La fecha de compromiso no puede ser anterior a la apertura.';
  end if;
  update ordenes_trabajo set fecha_compromiso = p_fecha where id = p_ot;
end $$;

-- ------------------------------------------------- Lectura del kardex para los tableros
-- El supervisor ve los indicadores de bodega y los preventivos (solo lectura).
create or replace function ve_kardex() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or rol_actual() = 'supervisor' $$;
do $$
declare t text;
begin
  foreach t in array array['inv_tomas','inv_toma_lineas','inv_conteos_mes','inv_cierres','compras','herramientas_prestamos',
                           'perdidas_insumos','cambios_componentes','recorrido_hunter','planes_preventivos','parametros_preventivos'] loop
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select ve_kardex()))', t);
  end loop;
end $$;

-- ------------------------------------------------- Costo de cada trabajo (solo con ver_costos)
create or replace view v_costos_trabajo as
select tr.id as trabajo_id, tr.orden_trabajo_id, tr.taller,
       coalesce(r.v, 0) as repuestos, coalesce(te.v, 0) as terceros, coalesce(mo.v, 0) as mano_obra,
       round(coalesce(r.v, 0) + coalesce(te.v, 0) + coalesce(mo.v, 0), 2) as total
  from ot_trabajos tr
  left join lateral (
    select round(sum((rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                     * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end), 2) as v
      from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.trabajo_id = tr.id and not rp.anulado) r on true
  left join lateral (
    select round(sum(coalesce(t.factura_valor, t.monto_aprobado, 0)), 2) as v
      from ot_terceros t where t.trabajo_id = tr.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(tt.horas * coalesce(tf.tarifa_hora, 0)), 2) as v
      from ot_trabajo_tecnicos tt
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tt.trabajo_id = tr.id and not tt.anulado) mo on true
 where not tr.anulado and tr.estado <> 'no_realizado' and (select tiene_permiso('ver_costos'));
grant select on v_costos_trabajo to authenticated;

-- Utilización: los imprevistos aprobados no le restan producción al técnico
-- → (horas estándar + horas de imprevistos aprobados) ÷ horas presentes.
create or replace function utilizacion_personal(p_desde date, p_hasta date) returns table (
  tecnico_id uuid, codigo text, nombres text, especialidad text, horas_presentes numeric, horas_estandar numeric, utilizacion numeric,
  dias_presente bigint, faltas bigint, atrasos bigint, imprevistos_min numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, t.especialidad,
         coalesce(a.hp, 0), coalesce(e.he, 0),
         case when coalesce(a.hp, 0) > 0 then round((coalesce(e.he, 0) + coalesce(i.mins, 0) / 60.0) / a.hp * 100, 1) end,
         coalesce(a.dp, 0), coalesce(a.fa, 0), coalesce(a.at, 0), coalesce(i.mins, 0)
    from tecnicos t
    left join lateral (select sum(horas_presentes) hp, count(*) filter (where estado in ('presente','atraso','permiso')) dp,
                              count(*) filter (where estado = 'falta') fa, count(*) filter (where estado = 'atraso') at
                         from asistencia where tecnico_id = t.id and fecha between p_desde and p_hasta) a on true
    left join lateral (select sum(tt.horas) he from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
                        where tt.tecnico_id = t.id and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
                          and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) e on true
    left join lateral (select sum(im.minutos) mins from ot_imprevistos im
                        where im.tecnico_id = t.id and not im.anulado and im.estado = 'aprobado'
                          and (im.creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta) i on true
   where t.activo and (tiene_permiso('gestion_personal') or t.id = tecnico_actual())
   order by t.codigo
$$;

-- ------------------------------------------------- Portal del técnico
create or replace function _tecnico_consulta(p_tecnico uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid := coalesce(p_tecnico, tecnico_actual());
begin
  if v is null then raise exception 'Su usuario no está vinculado a una ficha de técnico.'; end if;
  if v is distinct from tecnico_actual() and not (tiene_permiso('gestion_personal') or tiene_permiso('operar_ot')) then
    raise exception 'Solo puede ver su propia producción.';
  end if;
  return v;
end $$;

-- Producción estándar por día: horas estándar de los trabajos terminados (su parte), trabajos, imprevistos aprobados y horas presentes.
create or replace function produccion_tecnico(p_tecnico uuid, p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v uuid := _tecnico_consulta(p_tecnico); r jsonb;
begin
  with dias as (select d::date f from generate_series(p_desde, p_hasta, interval '1 day') d),
  he as (select (tr.terminado_en at time zone 'America/Guayaquil')::date f, sum(tt.horas) h, count(distinct tr.id) n
           from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id
          where tt.tecnico_id = v and not tt.anulado and not tr.anulado and tr.estado = 'terminado'
            and (tr.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1),
  im as (select (creado_en at time zone 'America/Guayaquil')::date f, sum(minutos) / 60.0 h from ot_imprevistos
          where tecnico_id = v and not anulado and estado = 'aprobado' and (creado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta group by 1),
  asi as (select fecha f, horas_presentes h, estado from asistencia where tecnico_id = v and fecha between p_desde and p_hasta),
  x as (select d.f, round(coalesce(he.h, 0), 2) horas, coalesce(he.n, 0) trabajos, round(coalesce(im.h, 0), 2) imprevistos, asi.h presentes, asi.estado
          from dias d left join he on he.f = d.f left join im on im.f = d.f left join asi on asi.f = d.f)
  select jsonb_build_object(
    'tecnico', (select jsonb_build_object('id', id, 'codigo', codigo, 'nombres', nombres, 'especialidad', especialidad) from tecnicos where id = v),
    'dias', coalesce(jsonb_agg(jsonb_build_object('fecha', f, 'horas', horas, 'trabajos', trabajos, 'imprevistos', imprevistos, 'presentes', presentes, 'estado', estado) order by f), '[]'),
    'horas', coalesce(sum(horas), 0), 'trabajos', coalesce(sum(trabajos), 0), 'imprevistos', coalesce(sum(imprevistos), 0),
    'presentes', coalesce(sum(presentes), 0),
    'utilizacion', case when coalesce(sum(presentes), 0) > 0 then round((sum(horas) + sum(imprevistos)) / sum(presentes) * 100, 1) end)
    into r from x;
  return r;
end $$;

-- Historial de intervenciones del técnico (terminadas o en curso, con su parte de horas).
create or replace function historial_tecnico(p_tecnico uuid, p_desde date, p_hasta date) returns table (
  fecha date, ot_numero text, orden_trabajo_id uuid, vehiculo text, taller text, sistema text, elemento text, intervencion text,
  cantidad numeric, complejidad text, estado text, tecnicos text, horas_trabajo numeric, mis_horas numeric)
language plpgsql stable security definer set search_path = public as $$
declare v uuid := _tecnico_consulta(p_tecnico);
begin
  return query
  select coalesce((tr.terminado_en at time zone 'America/Guayaquil')::date, (o.fecha_apertura at time zone 'America/Guayaquil')::date),
         o.numero, o.id, ve.codigo, tr.taller, tr.sistema_nombre, tr.elemento_nombre, tr.intervencion_nombre, tr.cantidad, tr.complejidad_nombre, tr.estado,
         (select string_agg(t2.codigo, ', ' order by t2.codigo) from ot_trabajo_tecnicos x join tecnicos t2 on t2.id = x.tecnico_id where x.trabajo_id = tr.id and not x.anulado),
         tr.horas_estandar, tt.horas
    from ot_trabajo_tecnicos tt join ot_trabajos tr on tr.id = tt.trabajo_id join ordenes_trabajo o on o.id = tr.orden_trabajo_id
    left join vehiculos ve on ve.id = o.vehiculo_id
   where tt.tecnico_id = v and not tt.anulado and not tr.anulado and not o.anulado and tr.estado <> 'no_realizado'
     and coalesce((tr.terminado_en at time zone 'America/Guayaquil')::date, (o.fecha_apertura at time zone 'America/Guayaquil')::date) between p_desde and p_hasta
   order by 1 desc, o.numero desc;
end $$;

-- Directorio: técnicos activos con teléfono y si hoy está ausente.
create or replace function contactos_taller() returns table (
  codigo text, nombres text, cargo text, especialidad text, telefono text, contacto_emergencia text, turno text, ausente text)
language sql stable security definer set search_path = public as $$
  select t.codigo, t.nombres, t.cargo, t.especialidad, t.telefono,
         case when rol_actual() in ('maestro','supervisor') or t.id = tecnico_actual() then t.contacto_emergencia end,
         tu.nombre,
         coalesce((select case a.tipo when 'vacaciones' then 'De vacaciones' when 'dia_libre' then 'Día libre' when 'permiso' then 'Con permiso' else 'Con licencia' end
                     from ausencias a where a.tecnico_id = t.id and not a.anulado and a.estado = 'aprobado'
                      and (now() at time zone 'America/Guayaquil')::date between a.desde and a.hasta limit 1),
                  (select case s.estado when 'falta' then 'No vino hoy' when 'vacaciones' then 'De vacaciones' when 'dia_libre' then 'Día libre'
                                        when 'permiso' then 'Con permiso' when 'licencia_medica' then 'Con licencia' end
                     from asistencia s where s.tecnico_id = t.id and s.fecha = (now() at time zone 'America/Guayaquil')::date))
    from tecnicos t left join turnos tu on tu.id = t.turno_id
   where t.activo and rol_actual() is not null
   order by t.especialidad, t.codigo
$$;

-- ------------------------------------------------- Tablero del taller
create or replace function tablero_taller(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_hoy date := (now() at time zone 'America/Guayaquil')::date; v_dias int := parametro_num('dias_retrabajo', 90)::int;
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with ot as (
    select o.*, compromiso_ot(o) as compromiso, ve.codigo as vehiculo,
           (o.fecha_apertura at time zone 'America/Guayaquil')::date as apertura_d,
           (o.fecha_cierre at time zone 'America/Guayaquil')::date as cierre_d,
           round((extract(epoch from (coalesce(o.fecha_cierre, now()) - o.fecha_apertura)) / 3600)::numeric, 1) as horas
      from ordenes_trabajo o left join vehiculos ve on ve.id = o.vehiculo_id where not o.anulado),
  abiertas as (select * from ot where estado <> 'entregado'),
  periodo as (select * from ot where apertura_d between p_desde and p_hasta),
  entregadas as (select * from ot where estado = 'entregado' and cierre_d between p_desde and p_hasta),
  trab as (select tr.*, o.vehiculo_id, o.numero, o.vehiculo from ot_trabajos tr join periodo o on o.id = tr.orden_trabajo_id where not tr.anulado),
  term as (select tr.id, tr.taller, tr.intervencion_id, tr.intervencion_nombre, tr.terminado_en, o.vehiculo_id, o.numero, ve.codigo as vehiculo
             from ot_trabajos tr join ordenes_trabajo o on o.id = tr.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
            where not tr.anulado and not o.anulado and tr.estado = 'terminado' and o.vehiculo_id is not null and tr.intervencion_id is not null),
  rt as (select a.taller, a.vehiculo, a.numero, a.intervencion_nombre, (a.terminado_en at time zone 'America/Guayaquil')::date as fecha,
                b.numero as ot_anterior, (b.terminado_en at time zone 'America/Guayaquil')::date as fecha_anterior
           from term a join lateral (select * from term b where b.vehiculo_id = a.vehiculo_id and b.intervencion_id = a.intervencion_id and b.numero <> a.numero
                                       and b.terminado_en < a.terminado_en and b.terminado_en >= a.terminado_en - make_interval(days => v_dias)
                                     order by b.terminado_en desc limit 1) b on true
          where (a.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta)
  select jsonb_build_object(
    'abiertas', (select count(*) from abiertas),
    'abiertas_estado', (select coalesce(jsonb_object_agg(estado, n), '{}') from (select estado, count(*) n from abiertas group by 1) x),
    'inmovilizadas', (select count(*) from abiertas where inmovilizado),
    'atrasadas', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'numero', numero, 'vehiculo', vehiculo, 'estado', estado, 'apertura', apertura_d,
                                   'compromiso', compromiso, 'dias_atraso', v_hoy - compromiso, 'inmovilizado', inmovilizado) order by compromiso), '[]')
                    from abiertas where compromiso < v_hoy),
    'parado_abiertas_h', (select coalesce(sum(horas), 0) from abiertas where inmovilizado),
    'parado_entregadas_h', (select coalesce(sum(horas), 0) from entregadas),
    'parado_promedio_h', (select round(avg(horas), 1) from entregadas),
    'ot_periodo', (select count(*) from periodo),
    'entregadas', (select count(*) from entregadas),
    'a_tiempo', (select count(*) from entregadas where cierre_d <= compromiso),
    'cumplimiento', (select case when count(*) > 0 then round(count(*) filter (where cierre_d <= compromiso) * 100.0 / count(*), 1) end from entregadas),
    'trabajos', (select count(*) from trab),
    'por_taller', (select coalesce(jsonb_object_agg(taller, x), '{}') from (
        select taller, jsonb_build_object('trabajos', count(*), 'hallazgo', count(*) filter (where origen = 'hallazgo'), 'chofer', count(*) filter (where origen = 'chofer'),
               'preventivo', count(*) filter (where origen = 'preventivo'), 'no_realizado', count(*) filter (where estado = 'no_realizado'),
               'terminados', count(*) filter (where estado = 'terminado'), 'horas', round(coalesce(sum(horas_estandar) filter (where estado = 'terminado'), 0), 2),
               'pct_hallazgos', case when count(*) > 0 then round(count(*) filter (where origen = 'hallazgo') * 100.0 / count(*), 1) end) x
          from trab group by taller) t),
    'pct_hallazgos', (select case when count(*) > 0 then round(count(*) filter (where origen = 'hallazgo') * 100.0 / count(*), 1) end from trab),
    'no_realizados', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'taller', taller, 'trabajo', intervencion_nombre,
                                   'motivo', motivo_no_realizado, 'detalle', detalle_no_realizado) order by numero), '[]') from trab where estado = 'no_realizado'),
    'retrabajos', (select coalesce(jsonb_agg(to_jsonb(rt) order by fecha desc), '[]') from rt),
    'terminados_periodo', (select count(*) from term where (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
    'dias_retrabajo', v_dias
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Gasto por vehículo (costo por km, clientes)
-- Gasto de la OT en el período (fecha de apertura): repuestos, terceros y mano de obra, por taller.
create or replace function tablero_mecanica(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with veh as (
    select v.id, v.codigo, v.placa, tv.nombre as tipo, cc.codigo as centro_costo, coalesce(cc.costo_por_km, false) as por_km
      from vehiculos v left join centros_costo cc on cc.id = v.centro_costo_id left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id),
  km as (
    select ve.id, sum(nullif(rh.km ->> clave_movil(ve.codigo), '')::numeric) as km
      from veh ve join recorrido_hunter rh on rh.fecha between p_desde and p_hasta group by ve.id),
  ot as (select o.id, o.vehiculo_id from ordenes_trabajo o where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  g as (select ot.vehiculo_id, count(distinct ot.id) as ots,
               sum(c.repuestos_mecanica) rep, sum(c.terceros_mecanica) ter, sum(c.mano_obra_mecanica) mo, sum(c.total_mecanica) tot, sum(c.total_soldadura) sol
          from ot left join v_ot_costos c on c.orden_trabajo_id = ot.id group by 1),
  h as (select ot.vehiculo_id, round(sum(tr.horas_estandar) filter (where tr.estado = 'terminado' and tr.taller = 'mecanica'), 2) horas
          from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado group by 1)
  select jsonb_build_object('ver_costos', v_costos,
    'unidades', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', ve.id, 'codigo', ve.codigo, 'placa', ve.placa, 'tipo', ve.tipo, 'centro_costo', ve.centro_costo,
        'por_km', ve.por_km, 'ots', coalesce(g.ots, 0), 'horas', coalesce(h.horas, 0), 'km', km.km,
        'repuestos', case when v_costos then g.rep end, 'terceros', case when v_costos then g.ter end, 'mano_obra', case when v_costos then g.mo end,
        'total', case when v_costos then g.tot end,
        'costo_km', case when v_costos and coalesce(km.km, 0) > 0 then round(coalesce(g.tot, 0) / km.km, 4) end)
      order by coalesce(g.tot, 0) desc, ve.codigo) filter (where ve.por_km or g.ots > 0), '[]'))
    into r
    from veh ve left join g on g.vehiculo_id = ve.id left join h on h.vehiculo_id = ve.id left join km on km.id = ve.id;
  return r;
end $$;

-- ------------------------------------------------- Soldadura
create or replace function tablero_soldadura(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos'); v_umbral numeric := parametro_num('umbral_renovado_pct', 55);
        v_meses int := parametro_num('meses_fabricar_comprar', 12)::int; v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with base as (
    select tr.id, tr.elemento_id, tr.sistema_nombre as zona, tr.elemento_nombre as elemento, coalesce(nullif(tr.causa, ''), 'Sin causa') as causa,
           tr.horas_estandar, tr.estado, o.id as ot_id, o.vehiculo_id, ve.codigo as vehiculo,
           coalesce(ve.fecha_ingreso_flota, case when ve.anio between 1980 and 2100 then make_date(ve.anio, 1, 1) end) as ingreso,
           (o.fecha_apertura at time zone 'America/Guayaquil')::date as fecha,
           (select total from v_costos_trabajo c where c.trabajo_id = tr.id) as costo
      from ot_trabajos tr join ordenes_trabajo o on o.id = tr.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
     where tr.taller = 'soldadura' and not tr.anulado and not o.anulado and tr.estado <> 'no_realizado'),
  per as (select *, case when ingreso is null then 'Sin dato'
                         when extract(year from age(fecha, ingreso)) < 3 then '0 a 2 años'
                         when extract(year from age(fecha, ingreso)) < 6 then '3 a 5 años'
                         when extract(year from age(fecha, ingreso)) < 11 then '6 a 10 años' else 'Más de 10 años' end as edad
            from base where fecha between p_desde and p_hasta),
  fc as (select b.vehiculo, b.elemento, b.zona, count(*) as veces, sum(b.costo) as gasto, e.costo_pieza_nueva
           from base b join elementos e on e.id = b.elemento_id
          where b.fecha > v_hoy - make_interval(months => v_meses) and b.vehiculo is not null and b.causa <> 'Fabricación nueva'
          group by 1, 2, 3, e.costo_pieza_nueva)
  select jsonb_build_object('ver_costos', v_costos, 'umbral_pct', v_umbral, 'meses', v_meses,
    'trabajos', (select count(*) from per), 'horas', (select coalesce(round(sum(horas_estandar), 2), 0) from per),
    'gasto', case when v_costos then (select coalesce(sum(costo), 0) from per) end,
    'por_causa', (select coalesce(jsonb_agg(x order by x->>'gasto' desc nulls last, (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', causa, 'trabajos', count(*), 'horas', round(sum(horas_estandar), 2), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by causa) t),
    'por_zona', (select coalesce(jsonb_agg(x order by (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', zona, 'trabajos', count(*), 'horas', round(sum(horas_estandar), 2), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by zona) t),
    'por_edad', (select coalesce(jsonb_agg(x order by x->>'k'), '[]') from (
        select jsonb_build_object('k', edad, 'trabajos', count(*), 'unidades', count(distinct vehiculo_id), 'horas', round(sum(horas_estandar), 2),
               'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x from per group by edad) t),
    'problema', (select coalesce(jsonb_agg(x order by (x->>'trabajos')::int desc), '[]') from (
        select jsonb_build_object('k', vehiculo, 'trabajos', count(*), 'ots', count(distinct ot_id), 'horas', round(sum(horas_estandar), 2), 'edad', min(edad),
               'zonas', string_agg(distinct zona, ', '), 'gasto', case when v_costos then round(coalesce(sum(costo), 0), 2) end) x
          from per where vehiculo is not null group by vehiculo order by count(*) desc, sum(horas_estandar) desc limit 15) t),
    'fabricar_comprar', case when v_costos then (select coalesce(jsonb_agg(jsonb_build_object('vehiculo', vehiculo, 'elemento', elemento, 'zona', zona, 'veces', veces,
            'gasto', round(coalesce(gasto, 0), 2), 'pieza_nueva', costo_pieza_nueva,
            'pct', case when costo_pieza_nueva > 0 then round(coalesce(gasto, 0) / costo_pieza_nueva * 100, 1) end,
            'conviene', case when costo_pieza_nueva > 0 and coalesce(gasto, 0) > costo_pieza_nueva * v_umbral / 100 then 'Pieza nueva'
                             when costo_pieza_nueva > 0 then 'Reparar' else 'Falta costo de pieza nueva' end)
          order by coalesce(gasto, 0) / nullif(costo_pieza_nueva, 0) desc nulls last, gasto desc nulls last), '[]') from fc where veces >= 2 or costo_pieza_nueva > 0 and gasto > 0) end
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Clientes (unidades rentadas)
create or replace function tablero_clientes(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with ot as (
    select o.id, o.numero, o.estado, (o.fecha_apertura at time zone 'America/Guayaquil')::date as fecha, (o.fecha_cierre at time zone 'America/Guayaquil')::date as cierre,
           ve.codigo as vehiculo, ve.placa, coalesce(o.cliente_id, ve.cliente_id) as cliente_id
      from ordenes_trabajo o join vehiculos ve on ve.id = o.vehiculo_id
     where not o.anulado and (o.cliente_id is not null or ve.propiedad = 'rentado')
       and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  ins as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, a.codigo, a.nombre, a.tipo, rp.taller,
                 rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0) as cantidad,
                 case when v_costos and a.tipo = 'CONTABLE' then rp.costo_unitario end as costo_unitario
            from ot join ot_repuestos rp on rp.orden_trabajo_id = ot.id and not rp.anulado join articulos a on a.id = rp.articulo_id),
  tra as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, tr.taller, tr.sistema_nombre, tr.elemento_nombre, tr.intervencion_nombre, tr.cantidad, tr.estado, tr.horas_estandar,
                 case when v_costos then (select mano_obra from v_costos_trabajo c where c.trabajo_id = tr.id) end as mano_obra
            from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado and tr.estado <> 'no_realizado'),
  ter as (select ot.cliente_id, ot.numero, ot.vehiculo, ot.fecha, t.descripcion, t.taller, p.nombre as proveedor, t.factura_numero,
                 case when v_costos then coalesce(t.factura_valor, t.monto_aprobado) end as valor
            from ot join ot_terceros t on t.orden_trabajo_id = ot.id and not t.anulado and t.estado <> 'cotizando' left join proveedores p on p.id = t.proveedor_id)
  select jsonb_build_object('ver_costos', v_costos, 'clientes', coalesce(jsonb_agg(jsonb_build_object(
      'cliente_id', c.id, 'cliente', c.nombre, 'ruc', c.ruc, 'correo', c.correo,
      'ots', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'placa', placa, 'fecha', fecha, 'estado', estado, 'cierre', cierre) order by fecha), '[]') from ot where ot.cliente_id = c.id),
      'insumos', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'codigo', codigo, 'articulo', nombre, 'tipo', tipo, 'taller', taller,
                   'cantidad', cantidad, 'costo_unitario', costo_unitario, 'total', round(cantidad * costo_unitario, 2)) order by fecha, numero), '[]') from ins where ins.cliente_id = c.id and cantidad > 0),
      'trabajos', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'taller', taller, 'sistema', sistema_nombre, 'elemento', elemento_nombre,
                   'trabajo', intervencion_nombre, 'cantidad', cantidad, 'estado', estado, 'horas', horas_estandar, 'mano_obra', mano_obra) order by fecha, numero), '[]') from tra where tra.cliente_id = c.id),
      'terceros', (select coalesce(jsonb_agg(jsonb_build_object('numero', numero, 'vehiculo', vehiculo, 'fecha', fecha, 'descripcion', descripcion, 'taller', taller,
                   'proveedor', proveedor, 'factura', factura_numero, 'valor', valor) order by fecha), '[]') from ter where ter.cliente_id = c.id)
    ) order by c.nombre), '[]'))
    into r from clientes c where exists (select 1 from ot where ot.cliente_id = c.id);
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function compromiso_ot(ordenes_trabajo), fijar_fecha_compromiso(uuid, date), ve_kardex(), produccion_tecnico(uuid, date, date),
      historial_tecnico(uuid, date, date), contactos_taller(), tablero_taller(date, date), tablero_mecanica(date, date),
      tablero_soldadura(date, date), tablero_clientes(date, date), utilizacion_personal(date, date) to authenticated;
revoke execute on function fijar_fecha_compromiso(uuid, date), produccion_tecnico(uuid, date, date), historial_tecnico(uuid, date, date),
       contactos_taller(), tablero_taller(date, date), tablero_mecanica(date, date), tablero_soldadura(date, date), tablero_clientes(date, date),
       _tecnico_consulta(uuid) from public, anon;

comment on view v_costos_trabajo is 'Costo de cada trabajo de la OT: repuestos asignados al trabajo, terceros y mano de obra (horas × tarifa). Solo con ver_costos.';

-- >>>>>>>>>>>>>>>>>>>> 019_fase7_compras.sql
set client_min_messages = warning;
-- =====================================================================
-- 019 · Fase 7 · Módulo de compras
--   - Rol nuevo "compras" (y permiso extra "compras" para sumarlo a otra persona).
--   - Solicitud de compra (SC) desde la OT, desde bodega o manual, con líneas
--     (artículo del kardex o descripción libre: repuestos, insumos, herramientas,
--     EPP, servicios…).
--   - Cotizaciones por proveedor con precio por línea (cuadro comparativo).
--   - Aprobación: hasta limite_aprobacion_compras ($500) decide compras; por
--     encima aprueba solo el maestro.
--   - La OC se emite en Alpwin: aquí se registra su número.
--   - Recepción total o parcial: crea sola la entrada en el kardex.
--   - Factura: número y valor, con aviso si supera lo aprobado.
--   Sin pagos ni cuentas por pagar (eso lo lleva contabilidad).
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Rol y permiso
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras']::text[]);
comment on column usuarios.rol is 'maestro | supervisor (asesor de servicios / jefe de patio) | bodega | tecnico | compras.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
      from usuarios u where u.id = usuario_actual() and u.activo), false)
$$;
-- Jefes: aprueban compras por encima del límite.
create or replace function es_jefe() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','supervisor'), false) $$;
-- Quién ve precios de compra: compras, jefes y quien ve costos.
create or replace function ve_precios_compra() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or es_jefe() or tiene_permiso('ver_costos') $$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('limite_aprobacion_compras', '500', 'numero', 'Compras con total hasta este valor las aprueba la persona de compras; por encima, solo el maestro.')
on conflict (clave) do nothing;
update configuracion set descripcion = 'Compras con total hasta este valor las aprueba la persona de compras; por encima, solo el maestro.' where clave = 'limite_aprobacion_compras';

-- ------------------------------------------------- Tablas
create table if not exists compras_solicitudes (
  id                 uuid primary key default gen_random_uuid(),
  numero             text unique,
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  origen             text not null default 'manual' check (origen in ('ot','bodega','manual')),
  orden_trabajo_id   uuid references ordenes_trabajo(id),
  vehiculo_id        uuid references vehiculos(id),
  taller             text check (taller in ('mecanica','soldadura')),
  tipo               text not null default 'repuesto' check (tipo in ('repuesto','insumo','herramienta','epp','servicio','otro')),
  prioridad          text not null default 'media' check (prioridad in ('alta','media','baja')),
  justificacion      text,
  estado             text not null default 'solicitado'
                     check (estado in ('solicitado','cotizando','por_aprobar','aprobado','ordenado','recibido_parcial','recibido','facturado')),
  cotizacion_id      uuid,
  monto_aprobado     numeric(12,2),
  propuesto_por      uuid references usuarios(id),
  propuesto_en       timestamptz,
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  aprobado_nivel     text check (aprobado_nivel in ('compras','jefe')),
  comentario_aprobacion text,
  oc_numero          text,
  oc_fecha           date,
  fecha_entrega_estimada date,
  factura_numero     text,
  factura_fecha      date,
  factura_valor      numeric(12,2),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (origen <> 'ot' or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
-- Por encima del límite aprueba solo el maestro.
alter table compras_solicitudes drop constraint if exists compras_solicitudes_aprobado_nivel_check;
update compras_solicitudes set aprobado_nivel = 'maestro' where aprobado_nivel = 'jefe';
alter table compras_solicitudes add constraint compras_solicitudes_aprobado_nivel_check check (aprobado_nivel in ('compras','maestro'));
create index if not exists compras_solicitudes_estado on compras_solicitudes (estado) where not anulado;
create index if not exists compras_solicitudes_ot on compras_solicitudes (orden_trabajo_id);

create table if not exists compras_lineas (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  numero_linea       int not null,
  articulo_id        uuid references articulos(id),
  descripcion        text not null,
  cantidad           numeric(14,3) not null check (cantidad > 0),
  unidad             text not null default 'UND',
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_lineas_sol on compras_lineas (solicitud_id);

create table if not exists compras_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  proveedor_id       uuid not null references proveedores(id),
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  referencia         text,
  plazo_entrega_dias int check (plazo_entrega_dias is null or plazo_entrega_dias >= 0),
  validez_dias       int,
  iva_pct            numeric(5,2) not null default 15,
  subtotal           numeric(12,2) not null default 0,
  total              numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_cotizaciones_sol on compras_cotizaciones (solicitud_id);

create table if not exists compras_cotizacion_items (
  id                 uuid primary key default gen_random_uuid(),
  cotizacion_id      uuid not null references compras_cotizaciones(id),
  linea_id           uuid not null references compras_lineas(id),
  precio_unitario    numeric(14,4) not null check (precio_unitario >= 0),
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  unique (cotizacion_id, linea_id)
);

create table if not exists compras_recepciones (
  id                 uuid primary key default gen_random_uuid(),
  solicitud_id       uuid not null references compras_solicitudes(id),
  fecha              date not null,
  documento          text,
  e2                 text,
  observacion        text,
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists compras_recepcion_items (
  id                 uuid primary key default gen_random_uuid(),
  recepcion_id       uuid not null references compras_recepciones(id),
  linea_id           uuid not null references compras_lineas(id),
  cantidad           numeric(14,3) not null check (cantidad > 0),
  movimiento_id      uuid references movimientos_inventario(id),
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- Entradas del kardex que vienen de una compra: solo se cambian desde Compras.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') then return new; end if;
  if tg_op = 'INSERT' and new.origen = 'compra' then raise exception 'Las entradas por compra se registran desde Compras (recepción).'; end if;
  if tg_op = 'UPDATE' and old.origen = 'compra' and (new.entrada, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Esta entrada viene de una compra: corríjala anulando la recepción en Compras.';
  end if;
  return new;
end $$;
drop trigger if exists t4_compra on movimientos_inventario;
create trigger t4_compra before insert or update on movimientos_inventario for each row execute function tg_movimiento_compra();

-- ------------------------------------------------- Permisos (RLS): se escribe solo con las funciones
do $$
declare t text;
begin
  foreach t in array array['compras_solicitudes','compras_lineas','compras_cotizaciones','compras_cotizacion_items','compras_recepciones','compras_recepcion_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
create policy leer on compras_solicitudes for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_lineas for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_recepciones for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_recepcion_items for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
create policy leer on compras_cotizaciones for select to authenticated using ((select ve_precios_compra()));
create policy leer on compras_cotizacion_items for select to authenticated using ((select ve_precios_compra()));

-- ------------------------------------------------- Funciones
create or replace function _compra(p_id uuid) returns compras_solicitudes
language plpgsql stable security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  if v.id is null then raise exception 'Solicitud de compra no encontrada.'; end if;
  if v.anulado then raise exception 'La solicitud % está anulada.', v.numero; end if;
  return v;
end $$;

-- Crear o editar la solicitud con sus líneas.
-- p: { id?, origen, orden_trabajo_id?, vehiculo_id?, taller?, tipo, prioridad, justificacion,
--      lineas: [{ id?, articulo_id?, descripcion, cantidad, unidad?, observacion? }], esperando_repuestos?: bool }
create or replace function guardar_solicitud_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; l jsonb; n int := 0; v_ids uuid[] := '{}'; v_lid uuid; v_ot ordenes_trabajo; v_desc text;
begin
  if not (tiene_permiso('compras') or tiene_permiso('operar_ot') or tiene_permiso('bodega')) then
    raise exception 'Su usuario no puede pedir compras.';
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]'::jsonb)) = 0 then raise exception 'Agregue al menos una línea (qué se compra y cuánto).'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid;
    if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
  end if;
  if nullif(p->>'id', '') is null then
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion)
    values (siguiente_numero('SC'),
            case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), case when tiene_permiso('bodega') and not tiene_permiso('compras') then 'bodega' else 'manual' end) end,
            v_ot.id, coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), nullif(p->>'taller', ''),
            coalesce(nullif(p->>'tipo', ''), 'repuesto'), coalesce(nullif(p->>'prioridad', ''), case when v_ot.inmovilizado then 'alta' else 'media' end),
            nullif(trim(p->>'justificacion'), ''))
    returning * into v;
  else
    v := _compra((p->>'id')::uuid);
    if v.estado not in ('solicitado','cotizando') then raise exception 'La solicitud ya está %: no se cambian sus líneas.', replace(v.estado, '_', ' '); end if;
    update compras_solicitudes set vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), taller = nullif(p->>'taller', ''),
           tipo = coalesce(nullif(p->>'tipo', ''), tipo), prioridad = coalesce(nullif(p->>'prioridad', ''), prioridad), justificacion = nullif(trim(p->>'justificacion'), '')
     where id = v.id returning * into v;
  end if;
  for l in select * from jsonb_array_elements(p->'lineas') loop
    v_desc := coalesce(nullif(trim(l->>'descripcion'), ''), (select nombre from articulos where id = nullif(l->>'articulo_id', '')::uuid));
    if v_desc is null then raise exception 'Cada línea necesita el artículo o la descripción.'; end if;
    if coalesce(_num(l->>'cantidad'), 0) <= 0 then raise exception 'La cantidad de “%” debe ser mayor a 0.', v_desc; end if;
    if nullif(l->>'id', '') is not null and exists (select 1 from compras_lineas where id = (l->>'id')::uuid and solicitud_id = v.id) then
      update compras_lineas set articulo_id = nullif(l->>'articulo_id', '')::uuid, descripcion = v_desc, cantidad = _num(l->>'cantidad'),
             unidad = coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), observacion = nullif(trim(l->>'observacion'), ''), anulado = false, anulado_motivo = null
       where id = (l->>'id')::uuid returning id into v_lid;
    else
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v.id), 0) + 1, nullif(l->>'articulo_id', '')::uuid, v_desc,
              _num(l->>'cantidad'), coalesce(nullif(trim(l->>'unidad'), ''), 'UND'), nullif(trim(l->>'observacion'), ''))
      returning id into v_lid;
    end if;
    v_ids := v_ids || v_lid; n := n + 1;
  end loop;
  update compras_lineas set anulado = true, anulado_motivo = 'Quitada de la solicitud' where solicitud_id = v.id and not anulado and id <> all(v_ids);
  -- Desde la OT: pasarla a "Esperando repuestos"
  if v_ot.id is not null and coalesce((p->>'esperando_repuestos')::boolean, false) and v_ot.estado not in ('esperando_repuestos','listo_entrega','control_calidad')
     and tiene_permiso('operar_ot') then
    perform cambiar_estado_ot(v_ot.id, 'esperando_repuestos', 'Compra ' || v.numero);
  end if;
  return jsonb_build_object('id', v.id, 'numero', v.numero, 'lineas', n);
end $$;

-- Cotización de un proveedor con el precio de cada línea.
-- p: { id?, solicitud_id, proveedor_id, fecha?, referencia?, plazo_entrega_dias?, validez_dias?, iva_pct?, observacion?, precios: [{linea_id, precio_unitario}] }
create or replace function guardar_cotizacion_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_cot uuid; x jsonb; v_sub numeric := 0;
begin
  if not tiene_permiso('compras') then raise exception 'Las cotizaciones las registra compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada: no se agregan cotizaciones.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor.'; end if;
  if jsonb_array_length(coalesce(p->'precios', '[]'::jsonb)) = 0 then raise exception 'Ponga el precio de al menos una línea.'; end if;
  if nullif(p->>'id', '') is null then
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v.id, (p->>'proveedor_id')::uuid, coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'referencia'), ''),
            nullif(p->>'plazo_entrega_dias', '')::int, nullif(p->>'validez_dias', '')::int, coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), nullif(trim(p->>'observacion'), ''))
    returning id into v_cot;
  else
    v_cot := (p->>'id')::uuid;
    if v.cotizacion_id = v_cot and v.estado = 'por_aprobar' then raise exception 'Esta cotización está esperando aprobación: no se cambia.'; end if;
    update compras_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), referencia = nullif(trim(p->>'referencia'), ''),
           plazo_entrega_dias = nullif(p->>'plazo_entrega_dias', '')::int, validez_dias = nullif(p->>'validez_dias', '')::int,
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_cot and solicitud_id = v.id and not anulado;
    if not found then raise exception 'Cotización no encontrada.'; end if;
  end if;
  for x in select * from jsonb_array_elements(p->'precios') loop
    continue when nullif(x->>'precio_unitario', '') is null;
    if not exists (select 1 from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado) then raise exception 'Línea no válida.'; end if;
    insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario) values (v_cot, (x->>'linea_id')::uuid, _num(x->>'precio_unitario'))
    on conflict (cotizacion_id, linea_id) do update set precio_unitario = excluded.precio_unitario;
  end loop;
  select coalesce(sum(round(i.precio_unitario * l.cantidad, 2)), 0) into v_sub
    from compras_cotizacion_items i join compras_lineas l on l.id = i.linea_id and not l.anulado where i.cotizacion_id = v_cot;
  update compras_cotizaciones set subtotal = v_sub where id = v_cot;
  if v.estado = 'solicitado' then update compras_solicitudes set estado = 'cotizando' where id = v.id; end if;
  return jsonb_build_object('id', v_cot, 'subtotal', v_sub);
end $$;

create or replace function anular_cotizacion_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not tiene_permiso('compras') then raise exception 'Las cotizaciones las maneja compras.'; end if;
  select s.* into v from compras_solicitudes s join compras_cotizaciones c on c.solicitud_id = s.id where c.id = p_id;
  if v.cotizacion_id = p_id and v.estado not in ('solicitado','cotizando') then raise exception 'Es la cotización elegida: no se anula.'; end if;
  update compras_cotizaciones set anulado = true, anulado_motivo = p_motivo where id = p_id;
end $$;

-- Elegir la cotización: hasta el límite aprueba compras; por encima queda "por aprobar" del maestro.
-- El maestro que elige aprueba directamente, sea cual sea el monto.
create or replace function elegir_cotizacion_compra(p_cotizacion uuid, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; c compras_cotizaciones; v_lim numeric := parametro_num('limite_aprobacion_compras', 500); v_falta int;
begin
  select * into c from compras_cotizaciones where id = p_cotizacion and not anulado;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  v := _compra(c.solicitud_id);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada.'; end if;
  select count(*) into v_falta from compras_lineas l where l.solicitud_id = v.id and not l.anulado
     and not exists (select 1 from compras_cotizacion_items i where i.cotizacion_id = c.id and i.linea_id = l.id);
  if v_falta > 0 then raise exception 'Esta cotización no tiene precio para % línea(s). Complete los precios o quite esas líneas.', v_falta; end if;
  if es_maestro() then
    update compras_solicitudes set estado = 'aprobado', cotizacion_id = c.id, monto_aprobado = c.total, aprobado_por = usuario_actual(), aprobado_en = now(),
           aprobado_nivel = case when c.total <= v_lim and tiene_permiso('compras') then 'compras' else 'maestro' end, comentario_aprobacion = nullif(trim(p_comentario), ''),
           propuesto_por = coalesce(propuesto_por, usuario_actual()), propuesto_en = coalesce(propuesto_en, now())
     where id = v.id;
    return jsonb_build_object('estado', 'aprobado', 'total', c.total);
  end if;
  if not tiene_permiso('compras') then raise exception 'Solo compras o el maestro eligen la cotización.'; end if;
  if c.total <= v_lim then
    update compras_solicitudes set estado = 'aprobado', cotizacion_id = c.id, monto_aprobado = c.total, aprobado_por = usuario_actual(), aprobado_en = now(),
           aprobado_nivel = 'compras', propuesto_por = usuario_actual(), propuesto_en = now(), comentario_aprobacion = nullif(trim(p_comentario), '')
     where id = v.id;
    return jsonb_build_object('estado', 'aprobado', 'total', c.total);
  end if;
  update compras_solicitudes set estado = 'por_aprobar', cotizacion_id = c.id, propuesto_por = usuario_actual(), propuesto_en = now(),
         comentario_aprobacion = nullif(trim(p_comentario), '') where id = v.id;
  return jsonb_build_object('estado', 'por_aprobar', 'total', c.total, 'limite', v_lim);
end $$;

-- El maestro aprueba o devuelve la propuesta de compras.
create or replace function resolver_aprobacion_compra(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not es_maestro() then raise exception 'Las compras por encima del límite las aprueba solo el maestro.'; end if;
  v := _compra(p_id);
  if v.estado <> 'por_aprobar' then raise exception 'La solicitud no está esperando aprobación.'; end if;
  if p_aprobar then
    update compras_solicitudes set estado = 'aprobado', monto_aprobado = (select total from compras_cotizaciones where id = v.cotizacion_id),
           aprobado_por = usuario_actual(), aprobado_en = now(), aprobado_nivel = 'maestro', comentario_aprobacion = nullif(trim(p_comentario), '')
     where id = v.id;
  else
    if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué la devuelve.'; end if;
    update compras_solicitudes set estado = 'cotizando', cotizacion_id = null, comentario_aprobacion = 'Devuelta: ' || trim(p_comentario) where id = v.id;
  end if;
end $$;

-- OC emitida en Alpwin.
create or replace function registrar_oc_compra(p_id uuid, p_numero text, p_fecha date, p_entrega date default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not tiene_permiso('compras') then raise exception 'La OC la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'Primero se aprueba la compra; después se registra la OC.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de OC de Alpwin.'; end if;
  if p_entrega is not null and p_entrega < coalesce(p_fecha, v.fecha) then raise exception 'La entrega estimada no puede ser antes de la OC.'; end if;
  update compras_solicitudes set oc_numero = trim(p_numero), oc_fecha = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date),
         fecha_entrega_estimada = coalesce(p_entrega, coalesce(p_fecha, current_date) + (select plazo_entrega_dias from compras_cotizaciones where id = v.cotizacion_id)),
         estado = case when estado = 'aprobado' then 'ordenado' else estado end
   where id = v.id;
end $$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric; v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  select coalesce(sum(greatest(l.cantidad - coalesce(r.q, 0), 0)), 0), coalesce(sum(r.q), 0) into v_pend, v_rec
    from compras_lineas l
    left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
   where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 then case when oc_numero is not null then 'ordenado' else 'aprobado' end
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id;
end $$;

-- Recepción (total o parcial). Las líneas con artículo del kardex entran solas a bodega.
-- p: { solicitud_id, fecha, documento (factura o guía), e2?, observacion?, actualizar_costo?: bool, items: [{linea_id, cantidad}] }
create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v.oc_numero is null then raise exception 'Falta registrar el número de OC de Alpwin antes de recibir.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    select l.cantidad - coalesce(sum(ri.cantidad), 0) into v_pend from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id;
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              'Compra ' || v.numero || ' · OC ' || v.oc_numero, 'compra', null)
      returning id into v_mov;
      nk := nk + 1;
      if coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos') then
        select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
        if v_precio is not null then
          insert into articulos_costos (articulo_id, costo) values (l.articulo_id, v_precio)
          on conflict (articulo_id) do update set costo = excluded.costo;
        end if;
      end if;
    end if;
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function anular_recepcion_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_sol uuid;
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la corrige bodega o compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  select solicitud_id into v_sol from compras_recepciones where id = p_id and not anulado;
  if v_sol is null then raise exception 'Recepción no encontrada.'; end if;
  perform set_config('taller.compra', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Recepción de compra anulada: ' || trim(p_motivo)
   where id in (select movimiento_id from compras_recepcion_items where recepcion_id = p_id and movimiento_id is not null) and not anulado;
  update compras_recepciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
  perform _estado_recepcion(v_sol);
end $$;

-- Factura del proveedor. Devuelve el aviso si supera lo aprobado más la tolerancia.
create or replace function registrar_factura_compra(p_id uuid, p_numero text, p_fecha date, p_valor numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_tol numeric := parametro_num('tolerancia_factura_pct', 10);
begin
  if not tiene_permiso('compras') then raise exception 'La factura la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('ordenado','recibido_parcial','recibido','facturado') then raise exception 'Registre primero la OC.'; end if;
  if coalesce(trim(p_numero), '') = '' or coalesce(p_valor, 0) <= 0 then raise exception 'Escriba el número y el valor de la factura.'; end if;
  update compras_solicitudes set factura_numero = trim(p_numero), factura_fecha = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date), factura_valor = p_valor where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('aviso', case when p_valor > v.monto_aprobado * (1 + v_tol / 100)
    then format('La factura ($%s) supera lo aprobado ($%s) en más del %s %%.', p_valor, v.monto_aprobado, v_tol) end);
end $$;

create or replace function anular_solicitud_compra(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  v := _compra(p_id);
  if not (tiene_permiso('compras') or es_jefe() or v.creado_por = usuario_actual()) then raise exception 'Solo compras, un jefe o quien la pidió la anulan.'; end if;
  if exists (select 1 from compras_recepciones where solicitud_id = v.id and not anulado) then raise exception 'Ya tiene recepciones: anúlelas primero.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update compras_solicitudes set anulado = true, anulado_motivo = trim(p_motivo) where id = v.id;
end $$;

-- ------------------------------------------------- Vista de la lista
create or replace view v_compras as
select s.id, s.numero, s.fecha, s.origen, s.orden_trabajo_id, o.numero as ot_numero, s.vehiculo_id, ve.codigo as vehiculo, s.taller, s.tipo, s.prioridad,
       s.justificacion, s.estado, s.anulado, s.anulado_motivo, s.oc_numero, s.oc_fecha, s.fecha_entrega_estimada, s.factura_numero, s.factura_fecha,
       s.aprobado_nivel, s.aprobado_en, s.comentario_aprobacion, s.creado_en,
       uc.nombre_completo as solicitante, ua.nombre_completo as aprobado_por_nombre, pr.nombre as proveedor, s.cotizacion_id,
       case when (select ve_precios_compra()) then s.monto_aprobado end as monto_aprobado,
       case when (select ve_precios_compra()) then s.factura_valor end as factura_valor,
       case when (select ve_precios_compra()) then c.total end as total_propuesto,
       (select count(*) from compras_lineas l where l.solicitud_id = s.id and not l.anulado) as lineas,
       (select string_agg(l.descripcion, ' · ' order by l.numero_linea) from compras_lineas l where l.solicitud_id = s.id and not l.anulado) as detalle,
       (select count(*) from compras_cotizaciones x where x.solicitud_id = s.id and not x.anulado) as cotizaciones,
       (select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) as ultima_recepcion,
       coalesce(o.inmovilizado and o.estado <> 'entregado' and not o.anulado, false) as vehiculo_parado,
       ((now() at time zone 'America/Guayaquil')::date - s.fecha) as dias_abierta
  from compras_solicitudes s
  left join ordenes_trabajo o on o.id = s.orden_trabajo_id
  left join vehiculos ve on ve.id = s.vehiculo_id
  left join usuarios uc on uc.id = s.creado_por
  left join usuarios ua on ua.id = s.aprobado_por
  left join compras_cotizaciones c on c.id = s.cotizacion_id
  left join proveedores pr on pr.id = c.proveedor_id
 where (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras to authenticated;

-- Líneas con lo recibido y lo pendiente.
create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, greatest(l.cantidad - coalesce(r.q, 0), 0) as pendiente
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;

-- ------------------------------------------------- Indicadores
create or replace function tablero_compras(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_precios boolean := ve_precios_compra(); v_hoy date := (now() at time zone 'America/Guayaquil')::date;
begin
  if not (tiene_permiso('compras') or es_jefe()) then raise exception 'Los indicadores de compras son para compras y los jefes.'; end if;
  with s as (select x.*, pr.nombre as proveedor, c.plazo_entrega_dias,
                    (select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = x.id and not rc.anulado) as recibida
               from compras_solicitudes x left join compras_cotizaciones c on c.id = x.cotizacion_id left join proveedores pr on pr.id = c.proveedor_id
              where not x.anulado),
  abiertas as (select * from s where estado not in ('recibido','facturado')),
  per as (select * from s where aprobado_en is not null and (aprobado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  ahorro as (select x.id, max(c.total) - min(c.total) filter (where c.id = x.cotizacion_id) as a
               from per x join compras_cotizaciones c on c.solicitud_id = x.id and not c.anulado group by x.id having count(*) >= 2)
  select jsonb_build_object('ver_precios', v_precios,
    'abiertas', (select count(*) from abiertas),
    'por_estado', (select coalesce(jsonb_object_agg(estado, n), '{}') from (select estado, count(*) n from abiertas group by 1) t),
    'por_aprobar', (select count(*) from s where estado = 'por_aprobar'),
    'atrasadas', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'numero', numero, 'proveedor', proveedor, 'oc', oc_numero, 'entrega', fecha_entrega_estimada,
                     'dias', v_hoy - fecha_entrega_estimada) order by fecha_entrega_estimada), '[]')
                    from abiertas where estado in ('ordenado','recibido_parcial') and fecha_entrega_estimada < v_hoy),
    'con_vehiculo_parado', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'numero', a.numero, 'estado', a.estado, 'ot', o.numero, 'vehiculo', ve.codigo,
                     'dias', v_hoy - a.fecha, 'proveedor', a.proveedor) order by a.fecha), '[]')
                    from abiertas a join ordenes_trabajo o on o.id = a.orden_trabajo_id join vehiculos ve on ve.id = o.vehiculo_id
                   where o.inmovilizado and o.estado <> 'entregado' and not o.anulado),
    'aprobadas', (select count(*) from per),
    'gasto', case when v_precios then (select coalesce(sum(coalesce(factura_valor, monto_aprobado)), 0) from per) end,
    'ahorro', case when v_precios then (select coalesce(sum(a), 0) from ahorro) end,
    'por_proveedor', (select coalesce(jsonb_agg(x order by (x->>'compras')::int desc), '[]') from (
        select jsonb_build_object('k', coalesce(proveedor, 'Sin proveedor'), 'compras', count(*),
               'gasto', case when v_precios then round(sum(coalesce(factura_valor, monto_aprobado)), 2) end,
               'dias_entrega', round(avg(recibida - oc_fecha) filter (where recibida is not null and oc_fecha is not null), 1),
               'a_tiempo', count(*) filter (where recibida is not null and fecha_entrega_estimada is not null and recibida <= fecha_entrega_estimada),
               'con_fecha', count(*) filter (where recibida is not null and fecha_entrega_estimada is not null)) x from per group by proveedor) t),
    'por_tipo', (select coalesce(jsonb_agg(x order by (x->>'compras')::int desc), '[]') from (
        select jsonb_build_object('k', tipo, 'compras', count(*), 'gasto', case when v_precios then round(sum(coalesce(factura_valor, monto_aprobado)), 2) end) x from per group by tipo) t),
    'dias_aprobacion', (select round(avg(extract(epoch from (aprobado_en - creado_en)) / 86400)::numeric, 1) from per),
    'dias_entrega', (select round(avg(recibida - oc_fecha), 1) from per where recibida is not null and oc_fecha is not null),
    'aprobadas_compras', (select count(*) from per where aprobado_nivel = 'compras'),
    'aprobadas_maestro', (select count(*) from per where aprobado_nivel = 'maestro')
  ) into r;
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function es_jefe(), ve_precios_compra(), guardar_solicitud_compra(jsonb), guardar_cotizacion_compra(jsonb), anular_cotizacion_compra(uuid, text),
      elegir_cotizacion_compra(uuid, text), resolver_aprobacion_compra(uuid, boolean, text), registrar_oc_compra(uuid, text, date, date),
      recibir_compra(jsonb), anular_recepcion_compra(uuid, text), registrar_factura_compra(uuid, text, date, numeric), anular_solicitud_compra(uuid, text),
      tablero_compras(date, date) to authenticated;
revoke execute on function guardar_solicitud_compra(jsonb), guardar_cotizacion_compra(jsonb), anular_cotizacion_compra(uuid, text),
       elegir_cotizacion_compra(uuid, text), resolver_aprobacion_compra(uuid, boolean, text), registrar_oc_compra(uuid, text, date, date),
       recibir_compra(jsonb), anular_recepcion_compra(uuid, text), registrar_factura_compra(uuid, text, date, numeric), anular_solicitud_compra(uuid, text),
       tablero_compras(date, date), _compra(uuid), _estado_recepcion(uuid) from public, anon;

-- ------------------------------------------------- Diccionario de datos
comment on table compras_solicitudes is 'Solicitudes de compra (SC): desde la OT, desde bodega o manual. Estados: solicitado → cotizando → por_aprobar → aprobado → ordenado (OC de Alpwin) → recibido_parcial → recibido → facturado.';
comment on column compras_solicitudes.aprobado_nivel is 'compras (hasta limite_aprobacion_compras) | maestro (por encima del límite).';
comment on column compras_solicitudes.oc_numero is 'Número de la orden de compra emitida en Alpwin.';
comment on table compras_lineas is 'Qué se compra: artículo del kardex (entra solo a bodega al recibir) o descripción libre (servicios, herramientas, EPP…).';
comment on table compras_cotizaciones is 'Cotización de un proveedor; el total sale de los precios por línea más IVA.';
comment on table compras_cotizacion_items is 'Precio unitario de cada línea en cada cotización (cuadro comparativo).';
comment on table compras_recepciones is 'Recepciones (totales o parciales) con su factura o guía y el E2 de bodega.';
comment on table compras_recepcion_items is 'Cantidad recibida por línea y la entrada del kardex que generó.';

-- >>>>>>>>>>>>>>>>>>>> 020_fase8_actas_llantas.sql
set client_min_messages = warning;
-- =====================================================================
-- 020 · Fase 8 · Actas de entrega y recepción de unidades + llantas
--   - Rol nuevo "controlista" (y permiso extra "actas"): registra la constancia
--     del vehículo cuando el chofer sale libre, reingresa, es contratado, etc.
--   - Motivos nuevos de entrega y recepción.
--   - Firmas guardadas en la base (como el acta de la OT) en una sola llamada,
--     que también funciona desde la cola sin conexión.
--   - Llantas por posición (según la configuración de ejes): en las actas y en
--     la OT (estado al ingreso y novedades con su acción).
--   - Recepción comparada con la última entrega: accesorios perdidos (con valor
--     para descuento al chofer), daños nuevos y llantas que empeoraron.
--     Los daños y llantas pasan como hallazgos a la OT de la unidad (la abre si
--     no hay una abierta). Reporte de descuentos por chofer.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Rol y permiso
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas']::text[]);
comment on column usuarios.rol is 'maestro | supervisor (asesor de servicios / jefe de patio) | bodega | tecnico | compras | controlista (actas de entrega y recepción).';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo), false)
$$;

-- Las actas las corrige (anula) quien hace actas.
do $$
declare t text;
begin
  foreach t in array array['actas_recepcion','checklist_recepcion','actas_entrega','checklist_entrega','danos_vehiculo'] loop
    execute format('drop policy if exists modificar on %I', t);
    execute format($p$create policy modificar on %I for update to authenticated using ((select tiene_permiso('operar_ot') or tiene_permiso('actas')))$p$, t);
  end loop;
end $$;

-- ------------------------------------------------- Motivos
alter table actas_recepcion drop constraint if exists actas_recepcion_motivo_check;
alter table actas_recepcion add constraint actas_recepcion_motivo_check check (motivo in
  ('salida_libre','fin_relacion','cambio_unidad','ingreso_taller','siniestro','otro','cambio_conductor','vacaciones_permiso'));
alter table actas_entrega drop constraint if exists actas_entrega_motivo_check;
alter table actas_entrega add constraint actas_entrega_motivo_check check (motivo in
  ('reingreso','contratacion','cambio_unidad','salida_taller','reemplazo_temporal','otro','asignacion','cambio_conductor'));

-- ------------------------------------------------- Columnas nuevas
alter table actas_entrega add column if not exists firma_conductor_png text;
alter table actas_entrega add column if not exists firma_responsable_png text;
alter table actas_recepcion add column if not exists firma_conductor_png text;
alter table actas_recepcion add column if not exists firma_responsable_png text;
alter table actas_recepcion add column if not exists acta_entrega_ref_id uuid references actas_entrega(id);
alter table actas_recepcion add column if not exists orden_trabajo_id uuid references ordenes_trabajo(id);
alter table items_checklist add column if not exists valor_reposicion numeric(10,2) check (valor_reposicion is null or valor_reposicion >= 0);
comment on column actas_entrega.firma_conductor_png is 'Firma del chofer (imagen PNG en data URL).';
comment on column actas_entrega.firma_responsable_png is 'Firma de quien entrega por la empresa (imagen PNG en data URL).';
comment on column actas_recepcion.firma_conductor_png is 'Firma del chofer (imagen PNG en data URL).';
comment on column actas_recepcion.firma_responsable_png is 'Firma de quien recibe por la empresa (imagen PNG en data URL).';
comment on column actas_recepcion.acta_entrega_ref_id is 'Última acta de entrega de la unidad con la que se comparó esta recepción.';
comment on column actas_recepcion.orden_trabajo_id is 'OT a la que pasaron los daños y llantas nuevos como hallazgos.';
comment on column items_checklist.valor_reposicion is 'Valor a descontar al chofer si el accesorio falta al recibir la unidad (vacío = sin valor definido).';

-- ------------------------------------------------- Llantas
create table if not exists llantas_registro (
  id               uuid primary key default gen_random_uuid(),
  vehiculo_id      uuid not null references vehiculos(id),
  momento          text not null check (momento in ('acta_entrega','acta_recepcion','ot_ingreso','ot_novedad')),
  acta_entrega_id  uuid references actas_entrega(id),
  acta_recepcion_id uuid references actas_recepcion(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  posicion         text not null check (posicion ~ '^(E[0-9]+-(I|D|IE|II|DI|DE)|R[0-9])$'),
  estado           text not null check (estado in ('ok','desgaste','corte','perforada','reventada','presion_baja','falta')),
  labrado_mm       numeric(4,1) check (labrado_mm is null or (labrado_mm >= 0 and labrado_mm <= 40)),
  marca            text,
  serie            text,
  accion           text not null default 'ninguna' check (accion in ('ninguna','cambio','reparacion','rotacion','calibracion')),
  ot_repuesto_id   uuid references ot_repuestos(id),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (acta_entrega_id is not null or acta_recepcion_id is not null or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists llantas_registro_veh on llantas_registro (vehiculo_id, posicion, creado_en desc) where not anulado;
create index if not exists llantas_registro_ot on llantas_registro (orden_trabajo_id) where not anulado;
comment on table llantas_registro is 'Estado de cada llanta por posición: en el acta de entrega, en la de recepción, al ingresar a la OT y las novedades de la OT con su acción.';
comment on column llantas_registro.posicion is 'E<eje>-<lado>: I/D (eje simple), IE/II/DI/DE (eje doble: izquierda exterior/interior, derecha interior/exterior). R1, R2 = llanta de emergencia.';
comment on column llantas_registro.estado is 'ok | desgaste | corte (corte o chichón) | perforada | reventada | presion_baja | falta.';
comment on column llantas_registro.serie is 'Número de serie (número de fuego) de la llanta, si se controla.';
comment on column llantas_registro.accion is 'Solo en novedades de la OT: ninguna | cambio | reparacion | rotacion | calibracion.';
comment on column llantas_registro.ot_repuesto_id is 'Si la acción es cambio: el despacho de bodega de la llanta nueva.';

create or replace function gravedad_llanta(p text) returns int
language sql immutable as $$
  select case p when 'ok' then 0 when 'presion_baja' then 1 when 'desgaste' then 2 when 'corte' then 3
                when 'perforada' then 4 when 'reventada' then 5 when 'falta' then 6 else 0 end
$$;
create or replace function nombre_estado_llanta(p text) returns text
language sql immutable as $$
  select case p when 'ok' then 'OK' when 'presion_baja' then 'Presión baja' when 'desgaste' then 'Desgaste' when 'corte' then 'Corte / chichón'
                when 'perforada' then 'Perforada' when 'reventada' then 'Reventada' when 'falta' then 'Falta' else p end
$$;

-- ------------------------------------------------- Novedades atribuibles al chofer
create table if not exists actas_novedades (
  id               uuid primary key default gen_random_uuid(),
  acta_recepcion_id uuid not null references actas_recepcion(id),
  acta_entrega_id  uuid references actas_entrega(id),
  vehiculo_id      uuid not null references vehiculos(id),
  conductor_id     uuid not null references conductores(id),
  tipo             text not null check (tipo in ('accesorio','dano','llanta')),
  item_checklist_id uuid references items_checklist(id),
  posicion         text,
  descripcion      text not null,
  antes            text,
  ahora            text,
  valor            numeric(10,2),
  descuento        text not null default 'no_aplica' check (descuento in ('pendiente','aplicado','justificado','no_aplica')),
  comentario_descuento text,
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  hallazgo_id      uuid references ot_hallazgos(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists actas_novedades_conductor on actas_novedades (conductor_id, creado_en) where not anulado;
comment on table actas_novedades is 'Diferencias de la recepción frente a la última entrega: accesorios perdidos o dañados (descuento al chofer), daños nuevos y llantas que empeoraron (pasan como hallazgos a la OT).';
comment on column actas_novedades.descuento is 'Accesorios: pendiente → aplicado (se descontó) o justificado (no se descuenta). Daños y llantas: no_aplica.';

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- RLS: lectura para quien hace actas, opera el taller o gestiona personal; escritura solo con funciones.
alter table llantas_registro enable row level security;
alter table actas_novedades enable row level security;
drop policy if exists leer on llantas_registro;
drop policy if exists leer on actas_novedades;
create policy leer on llantas_registro for select to authenticated using ((select rol_actual() is not null));
create policy leer on actas_novedades for select to authenticated using ((select tiene_permiso('actas') or tiene_permiso('operar_ot') or tiene_permiso('gestion_personal')));
grant select on llantas_registro, actas_novedades to authenticated;
revoke insert, update, delete on llantas_registro, actas_novedades from authenticated;

-- ------------------------------------------------- Registro del acta completa (firmas incluidas)
-- p: { id_local, vehiculo_id, conductor_id, fecha_hora, lectura, combustible, motivo, observaciones,
--      checklist: [{item_checklist_id, resultado, observacion}], danos: [{numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion}],
--      llantas: [{posicion, estado, labrado_mm, marca, serie, observacion}], firma_conductor, firma_responsable }
-- En la recepción, "danos" son solo los daños NUEVOS (los de la entrega se muestran aparte).
create or replace function registrar_acta_completa(p_tipo text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_veh vehiculos; v_id uuid; v_num text; v_ref actas_entrega; v_cond conductores; x jsonb; v_ot ordenes_trabajo; v_h uuid;
        v_n_acc int := 0; v_n_dano int := 0; v_n_llanta int := 0; v_total numeric := 0; v_nov record;
        v_fecha timestamptz := coalesce(nullif(p->>'fecha_hora','')::timestamptz, now());
begin
  if p_tipo not in ('recepcion','entrega') then raise exception 'Tipo de acta no válido.'; end if;
  if not (tiene_permiso('actas') or tiene_permiso('operar_ot')) then raise exception 'Su usuario no puede registrar actas.'; end if;
  -- Reintento desde la cola: devuelve lo ya registrado
  if p_tipo = 'recepcion' then
    select id, numero into v_id, v_num from actas_recepcion where id_local = (p->>'id_local')::uuid;
  else
    select id, numero into v_id, v_num from actas_entrega where id_local = (p->>'id_local')::uuid;
  end if;
  if v_id is not null then return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'repetida', true); end if;

  select * into v_veh from vehiculos where id = nullif(p->>'vehiculo_id','')::uuid;
  if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
  select * into v_cond from conductores where id = nullif(p->>'conductor_id','')::uuid;
  if v_cond.id is null then raise exception 'Elija el chofer.'; end if;
  if nullif(p->>'lectura','') is null then raise exception 'Falta el kilometraje (u horómetro).'; end if;
  if (p->>'lectura')::numeric < v_veh.lectura_actual then
    raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
  end if;
  if coalesce(p->>'combustible','') = '' then raise exception 'Falta el nivel de combustible.'; end if;
  if coalesce(p->>'motivo','') = '' then raise exception 'Falta el motivo.'; end if;
  if coalesce(p->>'firma_conductor','') not like 'data:image/%' or coalesce(p->>'firma_responsable','') not like 'data:image/%' then
    raise exception 'Faltan las firmas del chofer y de la empresa.';
  end if;

  if p_tipo = 'entrega' then
    insert into actas_entrega (numero, id_local, vehiculo_id, conductor_id, entregado_por, fecha_hora, lectura, combustible, motivo, observaciones,
                               estado, firma_conductor_png, firma_responsable_png)
    values (siguiente_numero('AE'), (p->>'id_local')::uuid, v_veh.id, v_cond.id, usuario_actual(), v_fecha, (p->>'lectura')::numeric,
            p->>'combustible', p->>'motivo', nullif(trim(p->>'observaciones'),''), 'firmada', p->>'firma_conductor', p->>'firma_responsable')
    returning id, numero into v_id, v_num;
  else
    -- Se compara con la última entrega firmada de la unidad
    select * into v_ref from actas_entrega where vehiculo_id = v_veh.id and not anulado and estado = 'firmada' and fecha_hora <= v_fecha
     order by fecha_hora desc limit 1;
    insert into actas_recepcion (numero, id_local, vehiculo_id, conductor_id, recibido_por, fecha_hora, lectura, combustible, motivo, observaciones,
                                 estado, firma_conductor_png, firma_responsable_png, acta_entrega_ref_id)
    values (siguiente_numero('AR'), (p->>'id_local')::uuid, v_veh.id, v_cond.id, usuario_actual(), v_fecha, (p->>'lectura')::numeric,
            p->>'combustible', p->>'motivo', nullif(trim(p->>'observaciones'),''), 'firmada', p->>'firma_conductor', p->>'firma_responsable', v_ref.id)
    returning id, numero into v_id, v_num;
  end if;

  for x in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    continue when coalesce(x->>'resultado','') = '';
    if p_tipo = 'recepcion' then
      insert into checklist_recepcion (acta_recepcion_id, item_checklist_id, resultado, observacion)
      values (v_id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'),''));
    else
      insert into checklist_entrega (acta_entrega_id, item_checklist_id, resultado, observacion)
      values (v_id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'),''));
    end if;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, acta_recepcion_id, acta_entrega_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, case when p_tipo = 'recepcion' then v_id end, case when p_tipo = 'entrega' then v_id end,
            (x->>'numero_marca')::int, x->>'vista', (x->>'posicion_x')::numeric, (x->>'posicion_y')::numeric, x->>'tipo_dano', nullif(trim(x->>'descripcion'),''));
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'llantas','[]'::jsonb)) loop
    insert into llantas_registro (vehiculo_id, momento, acta_entrega_id, acta_recepcion_id, posicion, estado, labrado_mm, marca, serie, observacion)
    values (v_veh.id, 'acta_' || p_tipo, case when p_tipo = 'entrega' then v_id end, case when p_tipo = 'recepcion' then v_id end,
            x->>'posicion', coalesce(nullif(x->>'estado',''), 'ok'), _num(x->>'labrado_mm'), nullif(upper(trim(x->>'marca')),''),
            nullif(upper(trim(x->>'serie')),''), nullif(trim(x->>'observacion'),''));
  end loop;

  -- Asignación del chofer y lectura de la unidad
  if p_tipo = 'entrega' then
    update vehiculos set conductor_asignado_id = v_cond.id where id = v_veh.id;
  else
    update vehiculos set conductor_asignado_id = null where id = v_veh.id and conductor_asignado_id = v_cond.id;
  end if;
  update vehiculos set lectura_actual = (p->>'lectura')::numeric, lectura_actual_fecha = v_fecha where id = v_veh.id and lectura_actual <= (p->>'lectura')::numeric;

  if p_tipo = 'entrega' then return jsonb_build_object('acta_id', v_id, 'numero', v_num); end if;

  -- ---------- Recepción: novedades frente a la última entrega
  if v_ref.id is not null then
    -- Accesorios: estaban OK al entregar y ahora faltan o están dañados
    insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, item_checklist_id, descripcion, antes, ahora, valor, descuento)
    select v_id, v_ref.id, v_veh.id, v_cond.id, 'accesorio', i.id,
           i.nombre || case when r.resultado = 'falta' then ' — falta' else ' — dañado' end || coalesce(': ' || r.observacion, ''),
           'ok', r.resultado, i.valor_reposicion, 'pendiente'
      from checklist_recepcion r join checklist_entrega e on e.item_checklist_id = r.item_checklist_id and e.acta_entrega_id = v_ref.id and e.resultado = 'ok'
      join items_checklist i on i.id = r.item_checklist_id
     where r.acta_recepcion_id = v_id and r.resultado in ('falta','danado');
    -- Llantas que empeoraron o cambiaron de serie
    insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, posicion, descripcion, antes, ahora)
    select v_id, v_ref.id, v_veh.id, v_cond.id, 'llanta', n.posicion,
           'Llanta ' || n.posicion || ': ' || case when gravedad_llanta(n.estado) > gravedad_llanta(a.estado)
                then nombre_estado_llanta(a.estado) || ' → ' || nombre_estado_llanta(n.estado)
                else 'cambió la serie ' || a.serie || ' → ' || coalesce(n.serie, '(sin serie)') end
             || coalesce(' (' || n.observacion || ')', ''),
           nombre_estado_llanta(a.estado) || coalesce(' · ' || a.serie, ''), nombre_estado_llanta(n.estado) || coalesce(' · ' || n.serie, '')
      from llantas_registro n join llantas_registro a on a.acta_entrega_id = v_ref.id and a.posicion = n.posicion and not a.anulado
     where n.acta_recepcion_id = v_id and not n.anulado
       and (gravedad_llanta(n.estado) > gravedad_llanta(a.estado) or (a.serie is not null and n.serie is distinct from a.serie));
  end if;
  -- Daños nuevos (los marcados en la recepción)
  insert into actas_novedades (acta_recepcion_id, acta_entrega_id, vehiculo_id, conductor_id, tipo, descripcion, ahora)
  select v_id, v_ref.id, v_veh.id, v_cond.id, 'dano', 'Daño nuevo #' || d.numero_marca || ' (' || d.vista || ', ' || d.tipo_dano || ')' || coalesce(': ' || d.descripcion, ''), d.tipo_dano
    from danos_vehiculo d where d.acta_recepcion_id = v_id and not d.anulado;

  select count(*) filter (where tipo = 'accesorio'), count(*) filter (where tipo = 'dano'), count(*) filter (where tipo = 'llanta'),
         coalesce(sum(valor) filter (where tipo = 'accesorio'), 0)
    into v_n_acc, v_n_dano, v_n_llanta, v_total from actas_novedades where acta_recepcion_id = v_id;

  -- Daños y llantas → hallazgos en la OT de la unidad (se abre si no hay una abierta)
  if v_n_dano + v_n_llanta > 0 then
    select * into v_ot from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado order by fecha_apertura desc limit 1;
    if v_ot.id is null then
      insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, prioridad, inmovilizado, estado,
                                   fecha_apertura, combustible, centro_costo_id, cliente_id, observaciones_recepcion)
      values (siguiente_numero('OT'), gen_random_uuid(), 'segmentos', v_veh.id, v_cond.id, (p->>'lectura')::numeric, 'correctivo', 'media', false, 'recepcion',
              v_fecha, p->>'combustible', v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end,
              'Abierta por el acta de recepción ' || v_num || ': novedades del chofer ' || v_cond.nombres || ' ' || v_cond.apellidos || '.')
      returning * into v_ot;
    end if;
    for v_nov in select * from actas_novedades where acta_recepcion_id = v_id and tipo in ('dano','llanta') loop
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller, estado)
      values (v_ot.id, 'Acta ' || v_num || ' · ' || v_nov.descripcion, case when v_nov.tipo = 'llanta' then 'mecanica' else 'soldadura' end, 'pendiente')
      returning id into v_h;
      update actas_novedades set orden_trabajo_id = v_ot.id, hallazgo_id = v_h where id = v_nov.id;
    end loop;
    update actas_recepcion set orden_trabajo_id = v_ot.id where id = v_id;
  end if;

  return jsonb_build_object('acta_id', v_id, 'numero', v_num, 'referencia', (select numero from actas_entrega where id = v_ref.id),
    'accesorios', v_n_acc, 'danos', v_n_dano, 'llantas', v_n_llanta, 'descuento', v_total, 'ot_numero', v_ot.numero, 'ot_id', v_ot.id);
end $$;

-- Descuentos: el jefe (o quien gestiona personal) marca aplicado o justificado.
create or replace function resolver_descuentos(p_ids uuid[], p_estado text, p_comentario text default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not (es_jefe() or tiene_permiso('gestion_personal')) then raise exception 'Los descuentos los resuelve el supervisor o el maestro.'; end if;
  if p_estado not in ('pendiente','aplicado','justificado') then raise exception 'Estado no válido.'; end if;
  if p_estado = 'justificado' and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué no se descuenta.'; end if;
  update actas_novedades set descuento = p_estado, comentario_descuento = nullif(trim(p_comentario), ''),
         resuelto_por = case when p_estado = 'pendiente' then null else usuario_actual() end, resuelto_en = case when p_estado = 'pendiente' then null else now() end
   where id = any(p_ids) and tipo = 'accesorio' and not anulado;
  get diagnostics n = row_count;
  return n;
end $$;

-- Valor a descontar (el jefe puede corregirlo antes de aplicar).
create or replace function corregir_valor_descuento(p_id uuid, p_valor numeric) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (es_jefe() or tiene_permiso('gestion_personal')) then raise exception 'Solo el supervisor o el maestro.'; end if;
  if p_valor is not null and p_valor < 0 then raise exception 'El valor no puede ser negativo.'; end if;
  update actas_novedades set valor = p_valor where id = p_id and tipo = 'accesorio' and descuento = 'pendiente';
  if not found then raise exception 'Solo se corrige un descuento pendiente.'; end if;
end $$;

-- ------------------------------------------------- Llantas en la OT
-- p_momento: 'ot_ingreso' (reemplaza el estado al ingreso) | 'ot_novedad' (agrega novedades)
-- p_filas: [{posicion, estado, labrado_mm, marca, serie, accion, ot_repuesto_id, observacion}]
create or replace function guardar_llantas_ot(p_ot uuid, p_momento text, p_filas jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; x jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Solo el supervisor registra las llantas de la OT.'; end if;
  if p_momento not in ('ot_ingreso','ot_novedad') then raise exception 'Momento no válido.'; end if;
  select * into v_ot from ordenes_trabajo where id = p_ot;
  if v_ot.id is null or v_ot.anulado or v_ot.estado = 'entregado' then raise exception 'La OT está cerrada o anulada.'; end if;
  if v_ot.vehiculo_id is null then raise exception 'La OT no tiene unidad.'; end if;
  if p_momento = 'ot_ingreso' then
    update llantas_registro set anulado = true, anulado_motivo = 'Reemplazado por un nuevo registro al ingreso'
     where orden_trabajo_id = p_ot and momento = 'ot_ingreso' and not anulado;
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_filas,'[]'::jsonb)) loop
    if p_momento = 'ot_novedad' and coalesce(x->>'accion','ninguna') = 'cambio' and nullif(x->>'ot_repuesto_id','') is not null
       and not exists (select 1 from ot_repuestos where id = (x->>'ot_repuesto_id')::uuid and orden_trabajo_id = p_ot and not anulado) then
      raise exception 'El despacho elegido no es de esta OT.';
    end if;
    insert into llantas_registro (vehiculo_id, momento, orden_trabajo_id, posicion, estado, labrado_mm, marca, serie, accion, ot_repuesto_id, observacion)
    values (v_ot.vehiculo_id, p_momento, p_ot, x->>'posicion', coalesce(nullif(x->>'estado',''),'ok'), _num(x->>'labrado_mm'),
            nullif(upper(trim(x->>'marca')),''), nullif(upper(trim(x->>'serie')),''),
            case when p_momento = 'ot_novedad' then coalesce(nullif(x->>'accion',''),'ninguna') else 'ninguna' end,
            nullif(x->>'ot_repuesto_id','')::uuid, nullif(trim(x->>'observacion'),''));
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function anular_llanta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare r llantas_registro;
begin
  select * into r from llantas_registro where id = p_id and not anulado;
  if r.id is null then raise exception 'Registro no encontrado.'; end if;
  if r.orden_trabajo_id is null or not tiene_permiso('operar_ot') then raise exception 'Solo se anulan las llantas de una OT, y las anula el supervisor.'; end if;
  if coalesce(length(trim(p_motivo)),0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update llantas_registro set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- ------------------------------------------------- Vistas
-- Último estado conocido de cada llanta de cada unidad (para precargar actas y OT).
-- Después de un cambio, una reparación o una calibración en la OT, la llanta queda OK.
drop view if exists v_llantas_actual;
create view v_llantas_actual as
select distinct on (l.vehiculo_id, l.posicion) l.vehiculo_id, l.posicion,
       case when l.accion in ('cambio','reparacion','calibracion') then 'ok' else l.estado end as estado,
       l.labrado_mm, l.marca, l.serie, l.momento, l.creado_en as fecha,
       coalesce(ae.numero, ar.numero, o.numero) as documento
  from llantas_registro l
  left join actas_entrega ae on ae.id = l.acta_entrega_id
  left join actas_recepcion ar on ar.id = l.acta_recepcion_id
  left join ordenes_trabajo o on o.id = l.orden_trabajo_id
 where not l.anulado
 order by l.vehiculo_id, l.posicion, l.creado_en desc;
alter view v_llantas_actual set (security_invoker = true);
grant select on v_llantas_actual to authenticated;

drop view if exists v_actas;
create view v_actas with (security_invoker = true) as
select 'recepcion'::text as tipo, a.id, a.numero, a.fecha_hora, a.vehiculo_id, v.codigo, v.placa,
       a.conductor_id, c.nombres || ' ' || c.apellidos as conductor, c.telefono as conductor_telefono,
       a.recibido_por as responsable_id, a.lectura, a.combustible, a.motivo, a.estado, a.anulado, a.anulado_motivo,
       u.nombre_completo as responsable, c.cedula as conductor_cedula, a.observaciones,
       (select count(*) from actas_novedades n where n.acta_recepcion_id = a.id and not n.anulado) as novedades,
       (select coalesce(sum(n.valor), 0) from actas_novedades n where n.acta_recepcion_id = a.id and not n.anulado and n.tipo = 'accesorio' and n.descuento in ('pendiente','aplicado')) as descuento,
       o.numero as ot_numero, a.orden_trabajo_id, ref.numero as referencia
  from actas_recepcion a join vehiculos v on v.id = a.vehiculo_id join conductores c on c.id = a.conductor_id
  left join usuarios u on u.id = a.recibido_por left join ordenes_trabajo o on o.id = a.orden_trabajo_id
  left join actas_entrega ref on ref.id = a.acta_entrega_ref_id
union all
select 'entrega', e.id, e.numero, e.fecha_hora, e.vehiculo_id, v.codigo, v.placa,
       e.conductor_id, c.nombres || ' ' || c.apellidos, c.telefono,
       e.entregado_por, e.lectura, e.combustible, e.motivo, e.estado, e.anulado, e.anulado_motivo,
       u.nombre_completo, c.cedula, e.observaciones, 0, 0, null, null, null
  from actas_entrega e join vehiculos v on v.id = e.vehiculo_id join conductores c on c.id = e.conductor_id
  left join usuarios u on u.id = e.entregado_por;
grant select on v_actas to authenticated;

create or replace view v_actas_novedades as
select n.id, n.tipo, n.descripcion, n.antes, n.ahora, n.valor, n.descuento, n.comentario_descuento, n.resuelto_en, n.posicion, n.anulado,
       a.id as acta_recepcion_id, a.numero as acta_numero, a.fecha_hora, a.motivo, ref.numero as entrega_numero, ref.fecha_hora as entrega_fecha,
       n.vehiculo_id, v.codigo as vehiculo, v.placa, n.conductor_id, c.cedula, c.nombres || ' ' || c.apellidos as conductor,
       i.nombre as accesorio, o.numero as ot_numero, n.orden_trabajo_id, ur.nombre_completo as resuelto_por, uc.nombre_completo as controlista
  from actas_novedades n
  join actas_recepcion a on a.id = n.acta_recepcion_id
  left join actas_entrega ref on ref.id = n.acta_entrega_id
  join vehiculos v on v.id = n.vehiculo_id
  join conductores c on c.id = n.conductor_id
  left join items_checklist i on i.id = n.item_checklist_id
  left join ordenes_trabajo o on o.id = n.orden_trabajo_id
  left join usuarios ur on ur.id = n.resuelto_por
  left join usuarios uc on uc.id = a.recibido_por
 where not a.anulado;
alter view v_actas_novedades set (security_invoker = true);
grant select on v_actas_novedades to authenticated;

-- Al anular una recepción, sus novedades dejan de contar.
create or replace function tg_acta_recepcion_anulada() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.anulado and not old.anulado then
    update actas_novedades set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada: ' || new.anulado_motivo where acta_recepcion_id = new.id and not anulado;
    update llantas_registro set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada' where acta_recepcion_id = new.id and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t5_anulada on actas_recepcion;
create trigger t5_anulada after update on actas_recepcion for each row execute function tg_acta_recepcion_anulada();
create or replace function tg_acta_entrega_anulada() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.anulado and not old.anulado then
    update llantas_registro set anulado = true, anulado_motivo = 'Acta ' || new.numero || ' anulada' where acta_entrega_id = new.id and not anulado;
  end if;
  return new;
end $$;
drop trigger if exists t5_anulada on actas_entrega;
create trigger t5_anulada after update on actas_entrega for each row execute function tg_acta_entrega_anulada();

-- ------------------------------------------------- Permisos de ejecución
grant execute on function registrar_acta_completa(text, jsonb), resolver_descuentos(uuid[], text, text), corregir_valor_descuento(uuid, numeric),
      guardar_llantas_ot(uuid, text, jsonb), anular_llanta(uuid, text), gravedad_llanta(text), nombre_estado_llanta(text) to authenticated;
revoke execute on function registrar_acta_completa(text, jsonb), resolver_descuentos(uuid[], text, text), corregir_valor_descuento(uuid, numeric),
       guardar_llantas_ot(uuid, text, jsonb), anular_llanta(uuid, text) from public, anon;

-- >>>>>>>>>>>>>>>>>>>> 021_fase9.sql
set client_min_messages = warning;
-- =====================================================================
-- 021 · Fase 9
--   1. Compras: tipo "Servicio de reparación" (envío al proveedor y vuelve
--      reparado al kardex). Espacio de fotos listo para cuando se activen.
--   2. La OC de Alpwin se escribe junto con la factura (se puede recibir sin OC)
--      y la factura se puede cargar desde el XML del SRI.
--   3. Bodega: editar o anular un repuesto ya despachado a una OT queda como
--      solicitud de cambio que aprueba el maestro (o quien tenga el permiso
--      "aprobar_cambios_bodega"). Foto del repuesto retirado (lista para activar).
--   4. No se despacha más de lo que hay en saldo (OT y rescates).
--   5. Rescates de unidades en ruta: orden de rescate, técnicos, bitácora,
--      repuestos despachados y liquidación (lo no usado vuelve al kardex), OT.
--   6. Portal de proveedores: rol "proveedor", invitaciones a cotizar, proformas
--      propias, avance, factura (XML) y tablero de pendiente por facturar.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- Roles y permisos
alter table usuarios add column if not exists proveedor_id uuid references proveedores(id);
comment on column usuarios.proveedor_id is 'Solo para el rol proveedor: a qué proveedor de Maestros representa.';
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista','proveedor'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas','aprobar_cambios_bodega']::text[]);
alter table usuarios drop constraint if exists usuarios_proveedor_check;
alter table usuarios add constraint usuarios_proveedor_check check (rol <> 'proveedor' or proveedor_id is not null) not valid;
comment on column usuarios.rol is 'maestro | supervisor | bodega | tecnico | compras | controlista | proveedor (portal de proveedores: solo ve lo suyo).';

-- El proveedor no es personal interno: rol_actual() no lo devuelve, así no pasa
-- ninguna regla de lectura del sistema (todas piden rol_actual() is not null).
create or replace function rol_actual() returns text
language sql stable security definer set search_path = public as $$
  select rol from usuarios where id = usuario_actual() and activo and rol <> 'proveedor'
$$;
create or replace function proveedor_actual() returns uuid
language sql stable security definer set search_path = public as $$
  select proveedor_id from usuarios where id = usuario_actual() and activo and rol = 'proveedor'
$$;
-- Cada usuario lee su propia ficha (el proveedor necesita la suya para entrar).
drop policy if exists leer on usuarios;
create policy leer on usuarios for select to authenticated using (rol_actual() is not null or id = usuario_actual());

-- Antes de cada consulta a la API: el proveedor solo puede usar las funciones del portal.
create or replace function antes_de_cada_consulta() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_ruta text := coalesce(current_setting('request.path', true), '');
begin
  if exists (select 1 from usuarios where id = usuario_actual() and rol = 'proveedor')
     and not (v_ruta like '/rpc/portal\_%' or v_ruta = '/usuarios') then
    raise exception 'Acceso no permitido para proveedores.' using errcode = '42501';
  end if;
end $$;
grant execute on function antes_de_cada_consulta(), proveedor_actual() to authenticated, anon;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    execute 'alter role authenticator set pgrst.db_pre_request = ''public.antes_de_cada_consulta''';
  end if;
end $$;
notify pgrst, 'reload config';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('exigir_foto_repuesto_retirado', 'no', 'texto', 'si = bodega no despacha un repuesto sin la foto del repuesto retirado (activar cuando se habiliten las fotos).')
on conflict (clave) do nothing;
alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC'));


-- ------------------------------------------------- 1-2. Compras: reparación, envío, factura con XML y OC
alter table compras_solicitudes drop constraint if exists compras_solicitudes_tipo_check;
alter table compras_solicitudes add constraint compras_solicitudes_tipo_check check (tipo in ('repuesto','insumo','herramienta','epp','servicio','reparacion','otro'));
alter table compras_solicitudes add column if not exists envio_fecha date;
alter table compras_solicitudes add column if not exists envio_guia text;
alter table compras_solicitudes add column if not exists envio_proveedor_id uuid references proveedores(id);
alter table compras_solicitudes add column if not exists factura_xml text;
alter table compras_solicitudes add column if not exists factura_ruc text;
alter table compras_solicitudes add column if not exists factura_clave_acceso text;
comment on column compras_solicitudes.tipo is 'repuesto | insumo | herramienta | epp | servicio | reparacion (se envía un repuesto a reparar y vuelve al kardex) | otro.';
comment on column compras_solicitudes.envio_fecha is 'Reparación: fecha en que el repuesto salió hacia el proveedor.';
comment on column compras_solicitudes.envio_guia is 'Reparación: guía o documento de salida.';
comment on column compras_solicitudes.factura_xml is 'XML de la factura electrónica (SRI) cargado en el sistema.';
comment on column compras_solicitudes.factura_clave_acceso is 'Clave de acceso de la factura electrónica.';

create or replace function registrar_envio_compra(p_id uuid, p_fecha date, p_guia text, p_proveedor uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'El envío lo registra compras o bodega.'; end if;
  v := _compra(p_id);
  if v.tipo <> 'reparacion' then raise exception 'Solo los servicios de reparación tienen envío.'; end if;
  if p_fecha is null then raise exception 'Escriba la fecha de envío.'; end if;
  update compras_solicitudes set envio_fecha = p_fecha, envio_guia = nullif(trim(p_guia), ''),
         envio_proveedor_id = coalesce(p_proveedor, (select proveedor_id from compras_cotizaciones where id = v.cotizacion_id), envio_proveedor_id)
   where id = v.id;
end $$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric; v compras_solicitudes;
begin
  select * into v from compras_solicitudes where id = p_id;
  select coalesce(sum(greatest(l.cantidad - coalesce(r.q, 0), 0)), 0), coalesce(sum(r.q), 0) into v_pend, v_rec
    from compras_lineas l
    left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
   where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 then 'aprobado'
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id;
end $$;

create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    select l.cantidad - coalesce(sum(ri.cantidad), 0) into v_pend from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id;
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), 'compra', null)
      returning id into v_mov;
      nk := nk + 1;
      if coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos') then
        select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
        if v_precio is not null then
          insert into articulos_costos (articulo_id, costo) values (l.articulo_id, v_precio)
          on conflict (articulo_id) do update set costo = excluded.costo;
        end if;
      end if;
    end if;
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function guardar_cotizacion_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_cot uuid; x jsonb; v_sub numeric := 0;
begin
  if not (tiene_permiso('compras') or _permitido('portal')) then raise exception 'Las cotizaciones las registra compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada: no se agregan cotizaciones.'; end if;
  if nullif(p->>'proveedor_id', '') is null then raise exception 'Elija el proveedor.'; end if;
  if jsonb_array_length(coalesce(p->'precios', '[]'::jsonb)) = 0 then raise exception 'Ponga el precio de al menos una línea.'; end if;
  if nullif(p->>'id', '') is null then
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v.id, (p->>'proveedor_id')::uuid, coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'referencia'), ''),
            nullif(p->>'plazo_entrega_dias', '')::int, nullif(p->>'validez_dias', '')::int, coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), nullif(trim(p->>'observacion'), ''))
    returning id into v_cot;
  else
    v_cot := (p->>'id')::uuid;
    if v.cotizacion_id = v_cot and v.estado = 'por_aprobar' then raise exception 'Esta cotización está esperando aprobación: no se cambia.'; end if;
    update compras_cotizaciones set proveedor_id = (p->>'proveedor_id')::uuid, fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), referencia = nullif(trim(p->>'referencia'), ''),
           plazo_entrega_dias = nullif(p->>'plazo_entrega_dias', '')::int, validez_dias = nullif(p->>'validez_dias', '')::int,
           iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), observacion = nullif(trim(p->>'observacion'), '')
     where id = v_cot and solicitud_id = v.id and not anulado;
    if not found then raise exception 'Cotización no encontrada.'; end if;
  end if;
  for x in select * from jsonb_array_elements(p->'precios') loop
    continue when nullif(x->>'precio_unitario', '') is null;
    if not exists (select 1 from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado) then raise exception 'Línea no válida.'; end if;
    insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario) values (v_cot, (x->>'linea_id')::uuid, _num(x->>'precio_unitario'))
    on conflict (cotizacion_id, linea_id) do update set precio_unitario = excluded.precio_unitario;
  end loop;
  select coalesce(sum(round(i.precio_unitario * l.cantidad, 2)), 0) into v_sub
    from compras_cotizacion_items i join compras_lineas l on l.id = i.linea_id and not l.anulado where i.cotizacion_id = v_cot;
  update compras_cotizaciones set subtotal = v_sub where id = v_cot;
  if v.estado = 'solicitado' then update compras_solicitudes set estado = 'cotizando' where id = v.id; end if;
  return jsonb_build_object('id', v_cot, 'subtotal', v_sub);
end $$;


-- Factura (con la OC de Alpwin y, si se carga, el XML del SRI).
-- p: { numero, fecha, valor, oc_numero, xml, ruc, clave_acceso }
create or replace function registrar_factura_compra(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_tol numeric := parametro_num('tolerancia_factura_pct', 10); v_valor numeric := _num(p->>'valor');
        v_ruc_prov text;
begin
  if not (tiene_permiso('compras') or _permitido('portal_factura')) then raise exception 'La factura la registra compras.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial','recibido','facturado') then raise exception 'La compra todavía no está aprobada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(v_valor, 0) <= 0 then raise exception 'Escriba el número y el valor de la factura.'; end if;
  select pr.ruc into v_ruc_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  update compras_solicitudes set factura_numero = trim(p->>'numero'), factura_fecha = coalesce(nullif(p->>'fecha','')::date, (now() at time zone 'America/Guayaquil')::date),
         factura_valor = v_valor, oc_numero = coalesce(nullif(trim(p->>'oc_numero'), ''), oc_numero), oc_fecha = coalesce(oc_fecha, case when nullif(trim(p->>'oc_numero'), '') is not null then (now() at time zone 'America/Guayaquil')::date end),
         factura_xml = coalesce(nullif(p->>'xml', ''), factura_xml), factura_ruc = coalesce(nullif(trim(p->>'ruc'), ''), factura_ruc),
         factura_clave_acceso = coalesce(nullif(trim(p->>'clave_acceso'), ''), factura_clave_acceso)
   where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('aviso', concat_ws(' ',
    case when v_valor > v.monto_aprobado * (1 + v_tol / 100) then format('La factura ($%s) supera lo aprobado ($%s) en más del %s %%.', v_valor, v.monto_aprobado, v_tol) end,
    case when nullif(trim(p->>'ruc'), '') is not null and v_ruc_prov is not null and trim(p->>'ruc') <> v_ruc_prov then format('El RUC del XML (%s) no es el del proveedor elegido (%s).', trim(p->>'ruc'), v_ruc_prov) end));
end $$;


-- ------------------------------------------------- 3-4. Bodega: saldo, foto del retirado y cambios con aprobación
alter table ot_repuestos add column if not exists foto_retirado text;
comment on column ot_repuestos.foto_retirado is 'Ruta de la foto del repuesto retirado (se exige cuando exigir_foto_repuesto_retirado = si).';
create or replace function parametro_texto(p_clave text, p_defecto text default null) returns text
language sql stable security definer set search_path = public as $$ select coalesce((select valor from configuracion where clave = p_clave), p_defecto) $$;
grant execute on function parametro_texto(text, text) to authenticated;

create table if not exists ot_repuestos_cambios (
  id               uuid primary key default gen_random_uuid(),
  repuesto_id      uuid not null references ot_repuestos(id),
  orden_trabajo_id uuid not null references ordenes_trabajo(id),
  tipo             text not null check (tipo in ('editar','anular')),
  datos            jsonb,
  motivo           text not null,
  estado           text not null default 'pendiente' check (estado in ('pendiente','aprobado','rechazado')),
  comentario       text,
  resuelto_por     uuid references usuarios(id),
  resuelto_en      timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create index if not exists ot_repuestos_cambios_pend on ot_repuestos_cambios (estado) where estado = 'pendiente';
comment on table ot_repuestos_cambios is 'Cambios que bodega pide sobre un repuesto ya despachado a una OT (corregir o anular). Los aprueba el maestro o quien tenga aprobar_cambios_bodega.';
create or replace function despachar_repuesto(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot uuid := (p->>'orden_trabajo_id')::uuid; v_rep ot_repuestos; v_trab ot_trabajos; d record;
        v_taller text; v_mov uuid; v_saldo numeric; v_tipo text; v_costo numeric;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha repuestos.'; end if;
  if not ot_abierta(v_ot) then raise exception 'La OT está cerrada o anulada: ya no se le despachan repuestos.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select tipo into v_tipo from articulos where id = (p->>'articulo_id')::uuid and not anulado;
  if v_tipo is null then raise exception 'El artículo no existe.'; end if;
  if nullif(p->>'tecnico_id', '') is null then raise exception 'Elija el técnico que retira.'; end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_ot and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := p->>'taller';
    if coalesce(v_taller, '') not in ('mecanica','soldadura') then raise exception 'Elija el trabajo o el taller al que va el repuesto.'; end if;
  end if;
  select saldo into v_saldo from v_saldos_articulo where id = (p->>'articulo_id')::uuid;
  if coalesce(v_saldo, 0) < (p->>'cantidad')::numeric then
    raise exception 'Saldo insuficiente: hay % y se quiere despachar %. No se despachan artículos sin saldo.', coalesce(v_saldo, 0), (p->>'cantidad')::numeric;
  end if;
  if parametro_texto('exigir_foto_repuesto_retirado', 'no') = 'si' and coalesce(p->>'foto_retirado', '') = '' then
    raise exception 'Falta la foto del repuesto retirado.';
  end if;
  v_costo := case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end;

  perform set_config('taller.desde_ot', 'si', true);
  perform pg_advisory_xact_lock(hashtext('ot_repuestos' || v_ot::text));
  insert into ot_repuestos (orden_trabajo_id, numero_linea, articulo_id, cantidad, tecnico_id, trabajo_id, taller, costo_unitario,
                            llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion, foto_retirado)
  values (v_ot, coalesce((select max(numero_linea) from ot_repuestos where orden_trabajo_id = v_ot), 0) + 1,
          (p->>'articulo_id')::uuid, (p->>'cantidad')::numeric, (p->>'tecnico_id')::uuid, v_trab.id, v_taller, v_costo,
          nullif(trim(p->>'llanta'), ''), nullif(p->>'motivo_llanta', ''), nullif(p->>'kit_embrague', ''),
          nullif(p->>'frenos', ''), nullif(p->>'aceite', ''), nullif(p->>'inyeccion', ''), nullif(trim(p->>'observacion'), ''), nullif(p->>'foto_retirado', ''))
  returning * into v_rep;

  select * into d from _datos_ot_kardex(v_ot);
  insert into movimientos_inventario (fecha, articulo_id, salida, orden_trabajo_id, ot_referencia, movil, vehiculo_id, km,
                                      llanta, motivo_llanta, kit_embrague, frenos, aceite, inyeccion, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, v_rep.articulo_id, v_rep.cantidad, v_ot, d.numero, d.movil, d.vehiculo_id, d.km,
          v_rep.llanta, v_rep.motivo_llanta, v_rep.kit_embrague, v_rep.frenos, v_rep.aceite, v_rep.inyeccion, _texto_salida(v_rep), 'ot')
  returning id into v_mov;
  update ot_repuestos set movimiento_id = v_mov where id = v_rep.id;

  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'numero_linea', v_rep.numero_linea, 'saldo', v_saldo);
end $$;

create or replace function editar_repuesto(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos; v_trab ot_trabajos; v_taller text; v_dev numeric; v_saldo numeric;
begin
  if not (tiene_permiso('bodega') or _permitido('cambio_aprobado')) then raise exception 'Solo bodega corrige repuestos.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  -- Sin el permiso de aprobar: queda como solicitud de cambio para el maestro
  if not (tiene_permiso('aprobar_cambios_bodega') or _permitido('cambio_aprobado')) then
    if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
    if coalesce(trim(p->>'motivo_cambio'), '') = '' then raise exception 'Escriba por qué se corrige (lo revisa el maestro).'; end if;
    if exists (select 1 from ot_repuestos_cambios where repuesto_id = p_id and estado = 'pendiente') then raise exception 'Esta línea ya tiene un cambio esperando aprobación.'; end if;
    insert into ot_repuestos_cambios (repuesto_id, orden_trabajo_id, tipo, datos, motivo) values (p_id, v_rep.orden_trabajo_id, 'editar', p - 'motivo_cambio', trim(p->>'motivo_cambio'));
    return jsonb_build_object('id', p_id, 'pendiente', true);
  end if;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  if coalesce((p->>'cantidad')::numeric, 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select coalesce(sum(cantidad), 0) into v_dev from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado;
  if (p->>'cantidad')::numeric < v_dev then
    raise exception 'Ya se devolvieron % unidades: la cantidad no puede ser menor.', v_dev;
  end if;
  if (p->>'cantidad')::numeric > v_rep.cantidad and coalesce((select saldo from v_saldos_articulo where id = v_rep.articulo_id), 0) < (p->>'cantidad')::numeric - v_rep.cantidad then
    raise exception 'Saldo insuficiente para aumentar la cantidad.';
  end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_trab from ot_trabajos where id = (p->>'trabajo_id')::uuid and orden_trabajo_id = v_rep.orden_trabajo_id and not anulado;
    if v_trab.id is null then raise exception 'El trabajo no pertenece a esta OT.'; end if;
    v_taller := v_trab.taller;
  else
    v_taller := coalesce(nullif(p->>'taller', ''), v_rep.taller);
  end if;
  perform set_config('taller.desde_ot', 'si', true);
  update ot_repuestos set cantidad = (p->>'cantidad')::numeric,
         tecnico_id = coalesce(nullif(p->>'tecnico_id', '')::uuid, tecnico_id), trabajo_id = v_trab.id, taller = v_taller,
         llanta = nullif(trim(p->>'llanta'), ''), motivo_llanta = nullif(p->>'motivo_llanta', ''), kit_embrague = nullif(p->>'kit_embrague', ''),
         frenos = nullif(p->>'frenos', ''), aceite = nullif(p->>'aceite', ''), inyeccion = nullif(p->>'inyeccion', ''),
         observacion = nullif(trim(p->>'observacion'), '')
   where id = p_id returning * into v_rep;
  update movimientos_inventario set salida = v_rep.cantidad, llanta = v_rep.llanta, motivo_llanta = v_rep.motivo_llanta,
         kit_embrague = v_rep.kit_embrague, frenos = v_rep.frenos, aceite = v_rep.aceite, inyeccion = v_rep.inyeccion,
         observacion = _texto_salida(v_rep)
   where id = v_rep.movimiento_id;
  select saldo into v_saldo from v_saldos_articulo where id = v_rep.articulo_id;
  return jsonb_build_object('id', v_rep.id, 'saldo', v_saldo);
end $$;

create or replace function anular_repuesto(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v_rep ot_repuestos;
begin
  if not (tiene_permiso('bodega') or _permitido('cambio_aprobado')) then raise exception 'Solo bodega anula repuestos.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo de la anulación.'; end if;
  select * into v_rep from ot_repuestos where id = p_id;
  if not (tiene_permiso('aprobar_cambios_bodega') or _permitido('cambio_aprobado')) then
    if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
    if exists (select 1 from ot_repuestos_cambios where repuesto_id = p_id and estado = 'pendiente') then raise exception 'Esta línea ya tiene un cambio esperando aprobación.'; end if;
    insert into ot_repuestos_cambios (repuesto_id, orden_trabajo_id, tipo, motivo) values (p_id, v_rep.orden_trabajo_id, 'anular', trim(p_motivo));
    return;
  end if;
  if v_rep.id is null or v_rep.anulado then raise exception 'La línea no existe o ya está anulada.'; end if;
  if not ot_abierta(v_rep.orden_trabajo_id) then raise exception 'La OT está cerrada o anulada: ya no se modifica.'; end if;
  perform set_config('taller.desde_ot', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Línea de repuesto anulada en la OT: ' || trim(p_motivo)
   where not anulado and (id = v_rep.movimiento_id or id in (select movimiento_id from ot_repuestos_devoluciones where repuesto_id = p_id and not anulado));
  update ot_repuestos_devoluciones set anulado = true, anulado_motivo = 'Línea anulada: ' || trim(p_motivo) where repuesto_id = p_id and not anulado;
  update ot_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;


create or replace function resolver_cambio_repuesto(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c ot_repuestos_cambios;
begin
  if not tiene_permiso('aprobar_cambios_bodega') then raise exception 'Los cambios de bodega los aprueba el maestro.'; end if;
  select * into c from ot_repuestos_cambios where id = p_id for update;
  if c.id is null or c.estado <> 'pendiente' then raise exception 'La solicitud no está pendiente.'; end if;
  if p_aprobar then
    perform set_config('taller.cambio_aprobado', 'si', true);
    if c.tipo = 'editar' then perform editar_repuesto(c.repuesto_id, c.datos); else perform anular_repuesto(c.repuesto_id, c.motivo); end if;
    perform set_config('taller.cambio_aprobado', '', true);
  elsif coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechaza.';
  end if;
  update ot_repuestos_cambios set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, comentario = nullif(trim(p_comentario), ''),
         resuelto_por = usuario_actual(), resuelto_en = now() where id = p_id;
end $$;

create or replace view v_repuestos_cambios as
select c.id, c.repuesto_id, c.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, c.tipo, c.datos, c.motivo, c.estado, c.comentario, c.creado_en, c.resuelto_en,
       r.numero_linea, a.codigo as articulo_codigo, a.nombre as articulo, r.cantidad as cantidad_actual, u.nombre_completo as pedido_por, ur.nombre_completo as resuelto_por
  from ot_repuestos_cambios c join ot_repuestos r on r.id = c.repuesto_id join articulos a on a.id = r.articulo_id
  join ordenes_trabajo o on o.id = c.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join usuarios u on u.id = c.creado_por left join usuarios ur on ur.id = c.resuelto_por
 where (select tiene_permiso('bodega') or tiene_permiso('operar_ot') or tiene_permiso('aprobar_cambios_bodega'));
grant select on v_repuestos_cambios to authenticated;

-- ------------------------------------------------- 5. Rescates de unidades en ruta
create table if not exists rescates (
  id               uuid primary key default gen_random_uuid(),
  numero           text unique,
  vehiculo_id      uuid not null references vehiculos(id),
  conductor_id     uuid references conductores(id),
  fecha_reporte    timestamptz not null default now(),
  ubicacion        text not null,
  falla_reportada  text not null,
  prioridad        text not null default 'alta' check (prioridad in ('alta','media','baja')),
  vehiculo_apoyo   text,
  estado           text not null default 'asignado' check (estado in ('asignado','en_curso','resuelto_en_ruta','requiere_taller','cerrado')),
  resultado        text,
  cerrado_en       timestamptz,
  cerrado_por      uuid references usuarios(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists rescate_tecnicos (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  tecnico_id       uuid not null references tecnicos(id),
  horas            numeric(6,2) check (horas is null or horas >= 0),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (rescate_id, tecnico_id)
);
create table if not exists rescate_bitacora (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  tecnico_id       uuid references tecnicos(id),
  fecha_hora       timestamptz not null default now(),
  tipo             text not null check (tipo in ('salida','llegada','diagnostico','trabajo','solucion','remolque','regreso','nota')),
  texto            text not null,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists rescate_repuestos (
  id               uuid primary key default gen_random_uuid(),
  rescate_id       uuid not null references rescates(id),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  tecnico_id       uuid references tecnicos(id),
  costo_unitario   numeric(14,4) not null default 0,
  movimiento_id    uuid references movimientos_inventario(id),
  usado            numeric(14,3) check (usado is null or usado >= 0),
  devuelto         numeric(14,3) not null default 0,
  devolucion_movimiento_id uuid references movimientos_inventario(id),
  liquidado_en     timestamptz,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists rescate_bitacora_r on rescate_bitacora (rescate_id, fecha_hora);
create index if not exists rescate_repuestos_r on rescate_repuestos (rescate_id);
comment on table rescates is 'Orden de rescate de una unidad en ruta (RC-año-número): técnicos asignados, bitácora, repuestos llevados y liquidación.';
comment on column rescates.estado is 'asignado → en_curso → resuelto_en_ruta | requiere_taller → cerrado.';
comment on table rescate_tecnicos is 'Técnicos asignados al rescate y sus horas reales (no suman a la producción estándar).';
comment on table rescate_bitacora is 'Bitácora del rescate que escribe el técnico: salida, llegada, diagnóstico, trabajo, solución, remolque, regreso.';
comment on table rescate_repuestos is 'Repuestos que bodega despacha al rescate. Al liquidar: lo usado queda como costo de la unidad y lo no usado vuelve al kardex.';

-- Entradas y salidas del kardex que vienen de compras o rescates: solo se cambian desde su módulo.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate') then raise exception 'Este movimiento se registra desde su módulo (Compras o Rescates).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case when old.origen = 'compra' then 'una compra' else 'un rescate' end;
  end if;
  return new;
end $$;

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['rescates','rescate_tecnicos','rescate_bitacora','rescate_repuestos','ot_repuestos_cambios'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual() is not null))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

create or replace function _rescate(p_id uuid) returns rescates
language plpgsql stable security definer set search_path = public as $$
declare v rescates;
begin
  select * into v from rescates where id = p_id;
  if v.id is null or v.anulado then raise exception 'Rescate no encontrado o anulado.'; end if;
  return v;
end $$;

-- p: { id?, vehiculo_id, conductor_id, fecha_reporte, ubicacion, falla_reportada, prioridad, vehiculo_apoyo, tecnicos: [uuid] }
create or replace function guardar_rescate(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; t text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Los rescates los asigna el supervisor.'; end if;
  if coalesce(trim(p->>'ubicacion'), '') = '' or coalesce(trim(p->>'falla_reportada'), '') = '' then raise exception 'Escriba dónde está la unidad y qué falla reporta.'; end if;
  if jsonb_array_length(coalesce(p->'tecnicos', '[]'::jsonb)) = 0 then raise exception 'Asigne al menos un técnico.'; end if;
  if nullif(p->>'id', '') is null then
    if nullif(p->>'vehiculo_id', '') is null then raise exception 'Elija la unidad.'; end if;
    insert into rescates (numero, vehiculo_id, conductor_id, fecha_reporte, ubicacion, falla_reportada, prioridad, vehiculo_apoyo)
    values (siguiente_numero('RC'), (p->>'vehiculo_id')::uuid, nullif(p->>'conductor_id', '')::uuid, coalesce(nullif(p->>'fecha_reporte', '')::timestamptz, now()),
            trim(p->>'ubicacion'), trim(p->>'falla_reportada'), coalesce(nullif(p->>'prioridad', ''), 'alta'), nullif(trim(p->>'vehiculo_apoyo'), ''))
    returning * into v;
  else
    v := _rescate((p->>'id')::uuid);
    if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
    update rescates set conductor_id = nullif(p->>'conductor_id', '')::uuid, ubicacion = trim(p->>'ubicacion'), falla_reportada = trim(p->>'falla_reportada'),
           prioridad = coalesce(nullif(p->>'prioridad', ''), prioridad), vehiculo_apoyo = nullif(trim(p->>'vehiculo_apoyo'), '') where id = v.id returning * into v;
  end if;
  for t in select jsonb_array_elements_text(p->'tecnicos') loop
    insert into rescate_tecnicos (rescate_id, tecnico_id) values (v.id, t::uuid) on conflict (rescate_id, tecnico_id) do nothing;
  end loop;
  return jsonb_build_object('id', v.id, 'numero', v.numero);
end $$;

-- Bitácora: la escribe un técnico asignado (o el supervisor). Salida → en curso; solución / remolque → resultado.
create or replace function registrar_bitacora_rescate(p_rescate uuid, p_tipo text, p_texto text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v rescates; v_tec uuid := tecnico_actual(); v_id uuid;
begin
  v := _rescate(p_rescate);
  if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
  if not (tiene_permiso('operar_ot') or exists (select 1 from rescate_tecnicos where rescate_id = v.id and tecnico_id = v_tec)) then
    raise exception 'Solo los técnicos asignados al rescate escriben su bitácora.';
  end if;
  if coalesce(trim(p_texto), '') = '' then raise exception 'Escriba lo que pasó.'; end if;
  insert into rescate_bitacora (rescate_id, tecnico_id, tipo, texto) values (v.id, v_tec, p_tipo, trim(p_texto)) returning id into v_id;
  update rescates set estado = case when p_tipo = 'solucion' then 'resuelto_en_ruta' when p_tipo = 'remolque' then 'requiere_taller'
                                    when estado = 'asignado' then 'en_curso' else estado end where id = v.id;
  return v_id;
end $$;

-- Bodega despacha al rescate (no más de lo que hay en saldo).
create or replace function despachar_rescate(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; v_saldo numeric; v_tipo text; v_mov uuid; v_id uuid; v_veh vehiculos;
begin
  if not tiene_permiso('bodega') then raise exception 'Solo bodega despacha repuestos.'; end if;
  v := _rescate((p->>'rescate_id')::uuid);
  if v.estado = 'cerrado' then raise exception 'El rescate está cerrado.'; end if;
  if coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'La cantidad debe ser mayor a 0.'; end if;
  select tipo into v_tipo from articulos where id = (p->>'articulo_id')::uuid and not anulado;
  if v_tipo is null then raise exception 'El artículo no existe.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = (p->>'articulo_id')::uuid;
  if coalesce(v_saldo, 0) < _num(p->>'cantidad') then
    raise exception 'Saldo insuficiente: hay % y se quiere despachar %. No se despachan artículos sin saldo.', coalesce(v_saldo, 0), _num(p->>'cantidad');
  end if;
  select * into v_veh from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.rescate', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, salida, ot_referencia, movil, vehiculo_id, observacion, origen)
  values ((now() at time zone 'America/Guayaquil')::date, (p->>'articulo_id')::uuid, _num(p->>'cantidad'), v.numero, v_veh.codigo, v_veh.id,
          'Rescate ' || v.numero || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'rescate')
  returning id into v_mov;
  insert into rescate_repuestos (rescate_id, articulo_id, cantidad, tecnico_id, costo_unitario, movimiento_id, observacion)
  values (v.id, (p->>'articulo_id')::uuid, _num(p->>'cantidad'), nullif(p->>'tecnico_id', '')::uuid,
          case when v_tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = (p->>'articulo_id')::uuid), 0) else 0 end,
          v_mov, nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', v_saldo - _num(p->>'cantidad'));
end $$;

-- Liquidación: cuánto se usó de cada línea; lo no usado vuelve al kardex.
-- p_items: [{id, usado}]
create or replace function liquidar_rescate(p_rescate uuid, p_items jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v rescates; x jsonb; r rescate_repuestos; v_dev numeric; v_mov uuid; n int := 0; v_veh vehiculos;
begin
  if not tiene_permiso('bodega') then raise exception 'La liquidación la registra bodega.'; end if;
  v := _rescate(p_rescate);
  select * into v_veh from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.rescate', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    select * into r from rescate_repuestos where id = (x->>'id')::uuid and rescate_id = v.id and not anulado for update;
    if r.id is null then raise exception 'Línea no válida.'; end if;
    if r.liquidado_en is not null then raise exception 'La línea de % ya está liquidada.', (select nombre from articulos where id = r.articulo_id); end if;
    if _num(x->>'usado') is null or _num(x->>'usado') < 0 or _num(x->>'usado') > r.cantidad then raise exception 'Lo usado debe estar entre 0 y %.', r.cantidad; end if;
    v_dev := r.cantidad - _num(x->>'usado'); v_mov := null;
    if v_dev > 0 then
      insert into movimientos_inventario (fecha, articulo_id, entrada, ot_referencia, movil, vehiculo_id, observacion, origen)
      values ((now() at time zone 'America/Guayaquil')::date, r.articulo_id, v_dev, v.numero, v_veh.codigo, v_veh.id, 'Devolución de rescate ' || v.numero || ' (no se usó)', 'rescate')
      returning id into v_mov;
    end if;
    update rescate_repuestos set usado = _num(x->>'usado'), devuelto = v_dev, devolucion_movimiento_id = v_mov, liquidado_en = now() where id = r.id;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function anular_repuesto_rescate(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare r rescate_repuestos;
begin
  if not tiene_permiso('aprobar_cambios_bodega') then raise exception 'Anular un despacho ya hecho lo aprueba el maestro.'; end if;
  select * into r from rescate_repuestos where id = p_id and not anulado;
  if r.id is null then raise exception 'Línea no encontrada.'; end if;
  if r.liquidado_en is not null then raise exception 'La línea ya está liquidada.'; end if;
  perform set_config('taller.rescate', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Despacho de rescate anulado: ' || trim(p_motivo) where id = r.movimiento_id;
  update rescate_repuestos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id;
end $$;

-- Cierre: horas reales de cada técnico y, si va al taller, se abre la OT con la bitácora.
-- p: { resultado: 'resuelto_en_ruta'|'requiere_taller', comentario, horas: [{tecnico_id, horas}], abrir_ot: bool, lectura }
create or replace function cerrar_rescate(p_id uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v rescates; x jsonb; v_ot ordenes_trabajo; v_veh vehiculos; v_bit text;
begin
  if not tiene_permiso('operar_ot') then raise exception 'El rescate lo cierra el supervisor.'; end if;
  v := _rescate(p_id);
  if v.estado = 'cerrado' then raise exception 'El rescate ya está cerrado.'; end if;
  if coalesce(p->>'resultado', '') not in ('resuelto_en_ruta','requiere_taller') then raise exception 'Elija cómo terminó el rescate.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'horas', '[]'::jsonb)) loop
    update rescate_tecnicos set horas = _num(x->>'horas') where rescate_id = v.id and tecnico_id = (x->>'tecnico_id')::uuid;
  end loop;
  if p->>'resultado' = 'requiere_taller' and coalesce((p->>'abrir_ot')::boolean, false) then
    select * into v_veh from vehiculos where id = v.vehiculo_id;
    select * into v_ot from ordenes_trabajo where vehiculo_id = v.vehiculo_id and estado <> 'entregado' and not anulado limit 1;
    if v_ot.id is null then
      select string_agg(to_char(b.fecha_hora at time zone 'America/Guayaquil', 'DD/MM HH24:MI') || ' ' || b.tipo || ': ' || b.texto, E'\n' order by b.fecha_hora)
        into v_bit from rescate_bitacora b where b.rescate_id = v.id and not b.anulado;
      insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada, prioridad, inmovilizado, estado,
                                   fecha_apertura, centro_costo_id, cliente_id, observaciones_recepcion)
      values (siguiente_numero('OT'), gen_random_uuid(), 'segmentos', v_veh.id, v.conductor_id, greatest(coalesce(_num(p->>'lectura'), v_veh.lectura_actual), v_veh.lectura_actual),
              'correctivo', v.falla_reportada, 'alta', true, 'recepcion', now(), v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end,
              'Viene del rescate ' || v.numero || ' (' || v.ubicacion || ').' || coalesce(E'\nBitácora:\n' || v_bit, ''))
      returning * into v_ot;
      insert into ot_solicitudes (orden_trabajo_id, descripcion, taller_sugerido) values (v_ot.id, 'Rescate ' || v.numero || ': ' || v.falla_reportada, 'mecanica');
    end if;
  end if;
  update rescates set estado = 'cerrado', resultado = p->>'resultado' || coalesce(': ' || nullif(trim(p->>'comentario'), ''), ''), cerrado_en = now(), cerrado_por = usuario_actual(),
         orden_trabajo_id = coalesce(v_ot.id, orden_trabajo_id) where id = v.id;
  return jsonb_build_object('ot_numero', v_ot.numero, 'ot_id', v_ot.id,
    'por_liquidar', (select count(*) from rescate_repuestos where rescate_id = v.id and not anulado and liquidado_en is null));
end $$;

create or replace view v_rescates as
select r.id, r.numero, r.vehiculo_id, ve.codigo as vehiculo, ve.placa, r.conductor_id, c.nombres || ' ' || c.apellidos as conductor, r.fecha_reporte, r.ubicacion,
       r.falla_reportada, r.prioridad, r.vehiculo_apoyo, r.estado, r.resultado, r.cerrado_en, r.orden_trabajo_id, o.numero as ot_numero, r.anulado, r.anulado_motivo, r.creado_en,
       (select string_agg(t.codigo, ', ' order by t.codigo) from rescate_tecnicos rt join tecnicos t on t.id = rt.tecnico_id where rt.rescate_id = r.id) as tecnicos,
       (select array_agg(rt.tecnico_id) from rescate_tecnicos rt where rt.rescate_id = r.id) as tecnico_ids,
       (select coalesce(sum(rt.horas), 0) from rescate_tecnicos rt where rt.rescate_id = r.id) as horas,
       (select count(*) from rescate_bitacora b where b.rescate_id = r.id and not b.anulado) as entradas_bitacora,
       (select count(*) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado) as repuestos,
       (select count(*) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado and x.liquidado_en is null) as por_liquidar,
       case when (select tiene_permiso('ver_costos')) then (select coalesce(sum(coalesce(x.usado, x.cantidad) * x.costo_unitario), 0) from rescate_repuestos x where x.rescate_id = r.id and not x.anulado) end as costo_repuestos
  from rescates r join vehiculos ve on ve.id = r.vehiculo_id left join conductores c on c.id = r.conductor_id left join ordenes_trabajo o on o.id = r.orden_trabajo_id
 where (select rol_actual() is not null);
grant select on v_rescates to authenticated;

create or replace view v_rescate_repuestos as
select x.id, x.rescate_id, x.articulo_id, a.codigo, a.nombre as articulo, a.tipo, x.cantidad, x.usado, x.devuelto, x.liquidado_en, x.observacion, x.creado_en, x.anulado,
       t.codigo as tecnico_codigo, case when (select tiene_permiso('ver_costos')) then x.costo_unitario end as costo_unitario
  from rescate_repuestos x join articulos a on a.id = x.articulo_id left join tecnicos t on t.id = x.tecnico_id
 where (select rol_actual() is not null);
grant select on v_rescate_repuestos to authenticated;

-- ------------------------------------------------- 6. Portal de proveedores
create table if not exists proveedor_invitaciones (
  id               uuid primary key default gen_random_uuid(),
  proveedor_id     uuid not null references proveedores(id),
  solicitud_id     uuid references compras_solicitudes(id),
  tercero_id       uuid references ot_terceros(id),
  mensaje          text,
  fecha_limite     date,
  cotizacion_compra_id uuid references compras_cotizaciones(id),
  cotizacion_tercero_id uuid references ot_cotizaciones(id),
  avance           text not null default 'pendiente' check (avance in ('pendiente','en_proceso','terminado')),
  avance_nota      text,
  avance_en        timestamptz,
  factura_numero   text,
  factura_fecha    date,
  factura_valor    numeric(12,2),
  factura_xml      text,
  factura_ruc      text,
  factura_clave_acceso text,
  factura_estado   text not null default 'sin_factura' check (factura_estado in ('sin_factura','por_revisar','aceptada','rechazada')),
  factura_comentario text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((solicitud_id is not null) <> (tercero_id is not null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists proveedor_invitaciones_unica on proveedor_invitaciones (proveedor_id, coalesce(solicitud_id, tercero_id)) where not anulado;
create table if not exists proveedor_proformas (
  id               uuid primary key default gen_random_uuid(),
  proveedor_id     uuid not null references proveedores(id),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  referencia       text,
  descripcion      text not null,
  unidad_texto     text,
  items            jsonb not null default '[]'::jsonb,
  iva_pct          numeric(5,2) not null default 15,
  subtotal         numeric(12,2) not null default 0,
  total            numeric(12,2) generated always as (round(subtotal * (1 + iva_pct / 100), 2)) stored,
  plazo_dias       int,
  estado           text not null default 'recibida' check (estado in ('recibida','vinculada','rechazada')),
  solicitud_id     uuid references compras_solicitudes(id),
  tercero_id       uuid references ot_terceros(id),
  comentario       text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
alter table ot_cotizaciones add column if not exists origen text not null default 'interna' check (origen in ('interna','proveedor'));
alter table compras_cotizaciones add column if not exists origen text not null default 'interna' check (origen in ('interna','proveedor'));
alter table ot_terceros add column if not exists factura_xml text;
alter table ot_terceros add column if not exists factura_fecha date;
comment on table proveedor_invitaciones is 'Pedido de cotización a un proveedor (de una solicitud de compra o de un trabajo de tercero de la OT), con su cotización, avance y factura subida por el proveedor.';
comment on table proveedor_proformas is 'Proformas que el proveedor envía por su cuenta desde el portal; compras las vincula a una solicitud o a un trabajo de tercero.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['proveedor_invitaciones','proveedor_proformas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''compras'') or tiene_permiso(''operar_ot'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- Invitar proveedores a cotizar (compras: solicitudes; compras o supervisor: terceros de OT).
create or replace function invitar_proveedores(p_solicitud uuid, p_tercero uuid, p_proveedores uuid[], p_mensaje text default null, p_fecha_limite date default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; v uuid;
begin
  if p_solicitud is not null and not tiene_permiso('compras') then raise exception 'Invita a cotizar la persona de compras.'; end if;
  if p_tercero is not null and not (tiene_permiso('compras') or tiene_permiso('operar_ot')) then raise exception 'Invita a cotizar compras o el supervisor.'; end if;
  if (p_solicitud is null) = (p_tercero is null) then raise exception 'Indique la solicitud o el trabajo de tercero.'; end if;
  foreach v in array coalesce(p_proveedores, '{}') loop
    insert into proveedor_invitaciones (proveedor_id, solicitud_id, tercero_id, mensaje, fecha_limite)
    values (v, p_solicitud, p_tercero, nullif(trim(p_mensaje), ''), p_fecha_limite) on conflict do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;

-- ¿Ganó el proveedor? (su cotización es la elegida o la aprobada)
create or replace function _invitacion_adjudicada(i proveedor_invitaciones) returns boolean
language sql stable security definer set search_path = public as $$
  select case when i.solicitud_id is not null then exists (select 1 from compras_solicitudes s where s.id = i.solicitud_id and s.cotizacion_id = i.cotizacion_compra_id
                                                              and s.estado not in ('solicitado','cotizando','por_aprobar') and not s.anulado)
              else exists (select 1 from ot_terceros t where t.id = i.tercero_id and t.cotizacion_id = i.cotizacion_tercero_id and t.estado <> 'cotizando' and not t.anulado) end
$$;

-- --------- Funciones del portal (las únicas que el proveedor puede llamar)
create or replace function portal_inicio() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_prov uuid := proveedor_actual(); r jsonb;
begin
  if v_prov is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  select jsonb_build_object(
    'proveedor', (select jsonb_build_object('id', id, 'nombre', nombre, 'ruc', ruc) from proveedores where id = v_prov),
    'iva_pct', parametro_num('iva_pct', 15),
    'invitaciones', coalesce((select jsonb_agg(x order by x->>'creado_en' desc) from (
      select jsonb_build_object('id', i.id, 'creado_en', i.creado_en, 'mensaje', i.mensaje, 'fecha_limite', i.fecha_limite, 'avance', i.avance, 'avance_nota', i.avance_nota,
             'factura_estado', case when coalesce((select s.factura_numero from compras_solicitudes s where s.id = i.solicitud_id), (select t.factura_numero from ot_terceros t where t.id = i.tercero_id)) is not null
                                     and _invitacion_adjudicada(i) then 'aceptada' else i.factura_estado end,
             'factura_numero', coalesce((select s.factura_numero from compras_solicitudes s where s.id = i.solicitud_id and _invitacion_adjudicada(i)), (select t.factura_numero from ot_terceros t where t.id = i.tercero_id and _invitacion_adjudicada(i)), i.factura_numero),
             'factura_valor', coalesce((select s.factura_valor from compras_solicitudes s where s.id = i.solicitud_id and _invitacion_adjudicada(i)), (select t.factura_valor from ot_terceros t where t.id = i.tercero_id and _invitacion_adjudicada(i)), i.factura_valor),
             'factura_comentario', i.factura_comentario,
             'adjudicada', _invitacion_adjudicada(i),
             'cerrada', case when i.solicitud_id is not null then (select s.estado not in ('solicitado','cotizando','por_aprobar') and s.cotizacion_id is distinct from i.cotizacion_compra_id from compras_solicitudes s where s.id = i.solicitud_id)
                             else (select t.estado <> 'cotizando' and t.cotizacion_id is distinct from i.cotizacion_tercero_id from ot_terceros t where t.id = i.tercero_id) end,
             'tipo', case when i.solicitud_id is not null then 'compra' else 'tercero' end,
             'documento', coalesce((select s.numero from compras_solicitudes s where s.id = i.solicitud_id), (select o.numero from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = i.tercero_id)),
             'clase', coalesce((select s.tipo from compras_solicitudes s where s.id = i.solicitud_id), 'tercero'),
             'unidad', coalesce((select ve.codigo from compras_solicitudes s join vehiculos ve on ve.id = s.vehiculo_id where s.id = i.solicitud_id),
                                (select ve.codigo from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id join vehiculos ve on ve.id = o.vehiculo_id where t.id = i.tercero_id)),
             'descripcion', coalesce((select coalesce(s.justificacion, '') from compras_solicitudes s where s.id = i.solicitud_id), (select t.descripcion from ot_terceros t where t.id = i.tercero_id)),
             'lineas', case when i.solicitud_id is not null then (select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'descripcion', l.descripcion, 'cantidad', l.cantidad, 'unidad', l.unidad, 'observacion', l.observacion,
                                 'precio', (select precio_unitario from compras_cotizacion_items ci where ci.cotizacion_id = i.cotizacion_compra_id and ci.linea_id = l.id)) order by l.numero_linea), '[]')
                                 from compras_lineas l where l.solicitud_id = i.solicitud_id and not l.anulado) end,
             'mi_cotizacion', coalesce((select jsonb_build_object('subtotal', c.subtotal, 'iva_pct', c.iva_pct, 'total', c.total, 'plazo', c.plazo_entrega_dias, 'referencia', c.referencia, 'observacion', c.observacion)
                                          from compras_cotizaciones c where c.id = i.cotizacion_compra_id and not c.anulado),
                                       (select jsonb_build_object('subtotal', c.subtotal, 'iva_pct', c.iva_pct, 'total', c.total, 'plazo', c.plazo_dias, 'observacion', c.observacion)
                                          from ot_cotizaciones c where c.id = i.cotizacion_tercero_id and not c.anulado))) x
        from proveedor_invitaciones i where i.proveedor_id = v_prov and not i.anulado) q), '[]'),
    'proformas', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'fecha', f.fecha, 'referencia', f.referencia, 'descripcion', f.descripcion, 'unidad_texto', f.unidad_texto,
                     'items', f.items, 'subtotal', f.subtotal, 'iva_pct', f.iva_pct, 'total', f.total, 'estado', f.estado, 'comentario', f.comentario,
                     'documento', coalesce((select numero from compras_solicitudes where id = f.solicitud_id), (select o.numero from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = f.tercero_id)))
                     order by f.creado_en desc) from proveedor_proformas f where f.proveedor_id = v_prov and not f.anulado), '[]')
  ) into r;
  return r;
end $$;

-- Cotizar una invitación. p: { referencia, plazo, iva_pct, observacion, precios: [{linea_id, precio_unitario}] (compras) | subtotal (terceros) }
create or replace function portal_cotizar(p_invitacion uuid, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones; v_cot jsonb; v_id uuid; v_ter ot_terceros;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if i.solicitud_id is not null then
    perform set_config('taller.portal', 'si', true);
    v_cot := guardar_cotizacion_compra(jsonb_build_object('id', (select id from compras_cotizaciones where id = i.cotizacion_compra_id and not anulado),
              'solicitud_id', i.solicitud_id, 'proveedor_id', i.proveedor_id, 'referencia', p->>'referencia', 'plazo_entrega_dias', p->>'plazo',
              'iva_pct', p->>'iva_pct', 'observacion', p->>'observacion', 'precios', p->'precios'));
    perform set_config('taller.portal', '', true);
    update compras_cotizaciones set origen = 'proveedor' where id = (v_cot->>'id')::uuid;
    update proveedor_invitaciones set cotizacion_compra_id = (v_cot->>'id')::uuid where id = i.id;
    return v_cot;
  end if;
  select * into v_ter from ot_terceros where id = i.tercero_id;
  if v_ter.anulado or v_ter.estado <> 'cotizando' then raise exception 'Ese trabajo ya no está en cotización.'; end if;
  if _num(p->>'subtotal') is null or _num(p->>'subtotal') <= 0 then raise exception 'Escriba el valor (subtotal sin IVA).'; end if;
  if i.cotizacion_tercero_id is not null and exists (select 1 from ot_cotizaciones where id = i.cotizacion_tercero_id and not anulado) then
    update ot_cotizaciones set subtotal = _num(p->>'subtotal'), iva_pct = coalesce(_num(p->>'iva_pct'), iva_pct), plazo_dias = _num(p->>'plazo')::int,
           observacion = nullif(trim(p->>'observacion'), '') where id = i.cotizacion_tercero_id returning id into v_id;
  else
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, observacion, origen)
    values (v_ter.id, i.proveedor_id, _num(p->>'subtotal'), coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), _num(p->>'plazo')::int, nullif(trim(p->>'observacion'), ''), 'proveedor')
    returning id into v_id;
    update proveedor_invitaciones set cotizacion_tercero_id = v_id where id = i.id;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

create or replace function portal_avance(p_invitacion uuid, p_avance text, p_nota text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'El avance se registra cuando el trabajo le fue adjudicado.'; end if;
  if p_avance not in ('pendiente','en_proceso','terminado') then raise exception 'Avance no válido.'; end if;
  update proveedor_invitaciones set avance = p_avance, avance_nota = nullif(trim(p_nota), ''), avance_en = now() where id = i.id;
end $$;

-- El proveedor sube su factura (XML opcional); compras la revisa y la acepta.
-- p: { numero, fecha, valor, xml, ruc, clave_acceso }
create or replace function portal_factura(p_invitacion uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'La factura se sube cuando el trabajo le fue adjudicado.'; end if;
  if i.factura_estado = 'aceptada' then raise exception 'La factura ya fue aceptada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'valor'), 0) <= 0 then raise exception 'Escriba el número y el valor de la factura (o cargue el XML).'; end if;
  update proveedor_invitaciones set factura_numero = trim(p->>'numero'), factura_fecha = nullif(p->>'fecha', '')::date, factura_valor = _num(p->>'valor'),
         factura_xml = nullif(p->>'xml', ''), factura_ruc = nullif(trim(p->>'ruc'), ''), factura_clave_acceso = nullif(trim(p->>'clave_acceso'), ''),
         factura_estado = 'por_revisar', factura_comentario = null where id = i.id;
end $$;

-- Proforma por su cuenta. p: { referencia, descripcion, unidad_texto, plazo, iva_pct, items: [{descripcion, cantidad, unidad, precio_unitario}] }
create or replace function portal_proforma(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_prov uuid := proveedor_actual(); v_id uuid; v_sub numeric;
begin
  if v_prov is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  if coalesce(trim(p->>'descripcion'), '') = '' then raise exception 'Describa el trabajo o los repuestos de la proforma.'; end if;
  if jsonb_array_length(coalesce(p->'items', '[]'::jsonb)) = 0 then raise exception 'Agregue al menos un ítem con su precio.'; end if;
  select round(sum(_num(x->>'cantidad') * _num(x->>'precio_unitario')), 2) into v_sub from jsonb_array_elements(p->'items') x;
  if coalesce(v_sub, 0) <= 0 then raise exception 'Los ítems necesitan cantidad y precio.'; end if;
  insert into proveedor_proformas (proveedor_id, referencia, descripcion, unidad_texto, items, iva_pct, subtotal, plazo_dias)
  values (v_prov, nullif(trim(p->>'referencia'), ''), trim(p->>'descripcion'), nullif(upper(trim(p->>'unidad_texto')), ''), p->'items',
          coalesce(_num(p->>'iva_pct'), parametro_num('iva_pct', 15)), v_sub, _num(p->>'plazo')::int)
  returning id into v_id;
  return v_id;
end $$;

create or replace function portal_anular_proforma(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update proveedor_proformas set anulado = true, anulado_motivo = coalesce(nullif(trim(p_motivo), ''), 'Retirada por el proveedor')
   where id = p_id and proveedor_id = proveedor_actual() and estado = 'recibida' and not anulado;
  if not found then raise exception 'Solo se retira una proforma que no ha sido vinculada.'; end if;
end $$;

-- --------- Lado de la empresa: proformas recibidas y facturas del proveedor
-- Vincular una proforma: crea la solicitud de compra con sus líneas y la cotización del proveedor,
-- o la agrega como cotización de un trabajo de tercero. p_tipo: 'nueva_solicitud' | 'tercero'
create or replace function vincular_proforma(p_id uuid, p_tipo text, p_tercero uuid default null, p_tipo_compra text default 'servicio') returns jsonb
language plpgsql security definer set search_path = public as $$
declare f proveedor_proformas; v_sol jsonb; v_cot jsonb; v_ter ot_terceros; v_c uuid;
begin
  if not tiene_permiso('compras') then raise exception 'Las proformas las vincula compras.'; end if;
  select * into f from proveedor_proformas where id = p_id and not anulado for update;
  if f.id is null or f.estado <> 'recibida' then raise exception 'La proforma ya fue vinculada o rechazada.'; end if;
  if p_tipo = 'nueva_solicitud' then
    v_sol := guardar_solicitud_compra(jsonb_build_object('tipo', coalesce(p_tipo_compra, 'servicio'), 'justificacion', 'Proforma ' || coalesce(f.referencia, '') || ' de ' || (select nombre from proveedores where id = f.proveedor_id) || ': ' || f.descripcion,
              'lineas', (select jsonb_agg(jsonb_build_object('descripcion', it->>'descripcion', 'cantidad', it->>'cantidad', 'unidad', coalesce(it->>'unidad', 'UND'))) from jsonb_array_elements(f.items) it)));
    v_cot := guardar_cotizacion_compra(jsonb_build_object('solicitud_id', v_sol->>'id', 'proveedor_id', f.proveedor_id, 'referencia', f.referencia, 'plazo_entrega_dias', f.plazo_dias,
              'iva_pct', f.iva_pct, 'observacion', 'Proforma enviada por el proveedor desde el portal',
              'precios', (select jsonb_agg(jsonb_build_object('linea_id', l.id, 'precio_unitario', (f.items -> (l.numero_linea - 1))->>'precio_unitario'))
                            from compras_lineas l where l.solicitud_id = (v_sol->>'id')::uuid and not l.anulado)));
    update compras_cotizaciones set origen = 'proveedor' where id = (v_cot->>'id')::uuid;
    insert into proveedor_invitaciones (proveedor_id, solicitud_id, cotizacion_compra_id, mensaje)
    values (f.proveedor_id, (v_sol->>'id')::uuid, (v_cot->>'id')::uuid, 'Proforma enviada por el proveedor') on conflict do nothing;
    update proveedor_proformas set estado = 'vinculada', solicitud_id = (v_sol->>'id')::uuid where id = f.id;
    return jsonb_build_object('solicitud_id', v_sol->>'id', 'numero', v_sol->>'numero');
  elsif p_tipo = 'tercero' then
    select * into v_ter from ot_terceros where id = p_tercero and not anulado;
    if v_ter.id is null or v_ter.estado <> 'cotizando' then raise exception 'El trabajo de tercero no existe o ya no está en cotización.'; end if;
    insert into ot_cotizaciones (tercero_id, proveedor_id, subtotal, iva_pct, plazo_dias, observacion, origen)
    values (v_ter.id, f.proveedor_id, f.subtotal, f.iva_pct, f.plazo_dias, 'Proforma ' || coalesce(f.referencia, '') || ': ' || f.descripcion, 'proveedor') returning id into v_c;
    insert into proveedor_invitaciones (proveedor_id, tercero_id, cotizacion_tercero_id, mensaje)
    values (f.proveedor_id, v_ter.id, v_c, 'Proforma enviada por el proveedor') on conflict do nothing;
    update proveedor_proformas set estado = 'vinculada', tercero_id = v_ter.id where id = f.id;
    return jsonb_build_object('tercero_id', v_ter.id, 'ot_numero', (select numero from ordenes_trabajo where id = v_ter.orden_trabajo_id));
  end if;
  raise exception 'Tipo de vínculo no válido.';
end $$;

create or replace function rechazar_proforma(p_id uuid, p_comentario text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'Las proformas las revisa compras.'; end if;
  if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo (lo verá el proveedor).'; end if;
  update proveedor_proformas set estado = 'rechazada', comentario = trim(p_comentario) where id = p_id and estado = 'recibida' and not anulado;
  if not found then raise exception 'La proforma ya no está pendiente.'; end if;
end $$;

-- Factura subida por el proveedor: compras la acepta (se registra en la compra o en el tercero) o la rechaza.
create or replace function resolver_factura_proveedor(p_invitacion uuid, p_aceptar boolean, p_comentario text default null, p_oc text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones; r jsonb := '{}'; v_ter ot_terceros;
begin
  if not tiene_permiso('compras') then raise exception 'Las facturas las revisa compras.'; end if;
  select * into i from proveedor_invitaciones where id = p_invitacion and not anulado for update;
  if i.id is null or i.factura_estado <> 'por_revisar' then raise exception 'No hay factura por revisar.'; end if;
  if not p_aceptar then
    if coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba el motivo (lo verá el proveedor).'; end if;
    update proveedor_invitaciones set factura_estado = 'rechazada', factura_comentario = trim(p_comentario) where id = i.id;
    return r;
  end if;
  if i.solicitud_id is not null then
    r := registrar_factura_compra(i.solicitud_id, jsonb_build_object('numero', i.factura_numero, 'fecha', i.factura_fecha, 'valor', i.factura_valor, 'oc_numero', p_oc,
           'xml', i.factura_xml, 'ruc', i.factura_ruc, 'clave_acceso', i.factura_clave_acceso));
  else
    select * into v_ter from ot_terceros where id = i.tercero_id;
    update ot_terceros set factura_numero = i.factura_numero, factura_valor = i.factura_valor, factura_fecha = i.factura_fecha, factura_xml = i.factura_xml,
           oc_numero = coalesce(nullif(trim(p_oc), ''), oc_numero), estado = 'facturado' where id = v_ter.id;
  end if;
  update proveedor_invitaciones set factura_estado = 'aceptada', factura_comentario = nullif(trim(p_comentario), '') where id = i.id;
  return r;
end $$;

-- --------- Tablero: pendiente por facturar (maestro y compras)
-- Todo lo adjudicado a proveedores (compras aprobadas y terceros de OT aprobados) sin factura al cierre del período.
create or replace function pendiente_por_facturar(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not (es_maestro() or tiene_permiso('compras')) then raise exception 'El pendiente por facturar lo ven el maestro y compras.'; end if;
  with items as (
    select 'compra'::text as origen, s.id, s.numero as documento, s.tipo as clase, pr.id as proveedor_id, pr.nombre as proveedor, s.monto_aprobado as monto,
           (s.aprobado_en at time zone 'America/Guayaquil')::date as aprobado, s.estado,
           case when s.estado in ('recibido','facturado') then 'terminado' when s.estado = 'recibido_parcial' then 'en_proceso'
                else coalesce((select i.avance from proveedor_invitaciones i where i.solicitud_id = s.id and i.proveedor_id = pr.id and not i.anulado), 'pendiente') end as avance,
           coalesce((select max(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado), s.fecha_entrega_estimada) as fecha_trabajo,
           s.factura_numero, s.factura_fecha, s.factura_valor, ve.codigo as unidad,
           (select i.factura_estado from proveedor_invitaciones i where i.solicitud_id = s.id and i.proveedor_id = pr.id and not i.anulado) as factura_portal
      from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id join proveedores pr on pr.id = c.proveedor_id
      left join vehiculos ve on ve.id = s.vehiculo_id
     where not s.anulado and s.aprobado_en is not null and (s.aprobado_en at time zone 'America/Guayaquil')::date <= p_hasta
    union all
    select 'tercero', t.id, o.numero, 'tercero', pr.id, pr.nombre, t.monto_aprobado, (t.aprobado_en at time zone 'America/Guayaquil')::date, t.estado,
           case when t.estado in ('retornado','facturado') then 'terminado' when t.estado = 'en_taller' then 'en_proceso'
                else coalesce((select i.avance from proveedor_invitaciones i where i.tercero_id = t.id and i.proveedor_id = pr.id and not i.anulado), 'pendiente') end,
           t.fecha_retorno, t.factura_numero, coalesce(t.factura_fecha, (t.actualizado_en at time zone 'America/Guayaquil')::date), t.factura_valor, ve.codigo,
           (select i.factura_estado from proveedor_invitaciones i where i.tercero_id = t.id and i.proveedor_id = pr.id and not i.anulado)
      from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id join proveedores pr on pr.id = t.proveedor_id
      left join vehiculos ve on ve.id = o.vehiculo_id
     where not t.anulado and t.estado <> 'cotizando' and t.aprobado_en is not null and (t.aprobado_en at time zone 'America/Guayaquil')::date <= p_hasta),
  pend as (select * from items where factura_numero is null or factura_fecha > p_hasta),
  fact as (select * from items where factura_numero is not null and factura_fecha between p_desde and p_hasta)
  select jsonb_build_object(
    'pendiente', (select coalesce(sum(monto), 0) from pend),
    'pendiente_terminado', (select coalesce(sum(monto), 0) from pend where avance = 'terminado'),
    'pendiente_en_proceso', (select coalesce(sum(monto), 0) from pend where avance <> 'terminado'),
    'facturado_periodo', (select coalesce(sum(factura_valor), 0) from fact),
    'facturas_por_revisar', (select count(*) from proveedor_invitaciones where factura_estado = 'por_revisar' and not anulado),
    'proformas_recibidas', (select count(*) from proveedor_proformas where estado = 'recibida' and not anulado),
    'por_proveedor', (select coalesce(jsonb_agg(x order by (x->>'monto')::numeric desc), '[]') from (
        select jsonb_build_object('proveedor', proveedor, 'items', count(*), 'monto', round(sum(monto), 2),
               'terminado', round(coalesce(sum(monto) filter (where avance = 'terminado'), 0), 2), 'en_proceso', round(coalesce(sum(monto) filter (where avance <> 'terminado'), 0), 2)) x
          from pend group by proveedor) t),
    'detalle', (select coalesce(jsonb_agg(to_jsonb(pend) - 'id' || jsonb_build_object('id', pend.id, 'dias', (now() at time zone 'America/Guayaquil')::date - pend.aprobado) order by pend.aprobado), '[]') from pend),
    'facturado', (select coalesce(jsonb_agg(to_jsonb(fact) order by fact.factura_fecha), '[]') from fact)
  ) into r;
  return r;
end $$;

-- Rescates en el costo por km: se suman al gasto de mecánica de la unidad.
create or replace view v_costo_rescates as
select r.vehiculo_id, (r.fecha_reporte at time zone 'America/Guayaquil')::date as fecha, sum(coalesce(x.usado, x.cantidad) * x.costo_unitario) as costo
  from rescates r join rescate_repuestos x on x.rescate_id = r.id and not x.anulado where not r.anulado group by 1, 2;

-- Costo por km con los repuestos usados en rescates.
create or replace function tablero_mecanica(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() not in ('maestro','supervisor') then raise exception 'Los tableros son para el supervisor y el maestro.'; end if;
  with veh as (
    select v.id, v.codigo, v.placa, tv.nombre as tipo, cc.codigo as centro_costo, coalesce(cc.costo_por_km, false) as por_km
      from vehiculos v left join centros_costo cc on cc.id = v.centro_costo_id left join tipos_vehiculo tv on tv.id = v.tipo_vehiculo_id),
  km as (
    select ve.id, sum(nullif(rh.km ->> clave_movil(ve.codigo), '')::numeric) as km
      from veh ve join recorrido_hunter rh on rh.fecha between p_desde and p_hasta group by ve.id),
  ot as (select o.id, o.vehiculo_id from ordenes_trabajo o where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
  g as (select ot.vehiculo_id, count(distinct ot.id) as ots,
               sum(c.repuestos_mecanica) rep, sum(c.terceros_mecanica) ter, sum(c.mano_obra_mecanica) mo, sum(c.total_mecanica) tot, sum(c.total_soldadura) sol
          from ot left join v_ot_costos c on c.orden_trabajo_id = ot.id group by 1),
  rs as (select vehiculo_id, sum(costo) as costo from v_costo_rescates where fecha between p_desde and p_hasta group by 1),
  h as (select ot.vehiculo_id, round(sum(tr.horas_estandar) filter (where tr.estado = 'terminado' and tr.taller = 'mecanica'), 2) horas
          from ot join ot_trabajos tr on tr.orden_trabajo_id = ot.id and not tr.anulado group by 1)
  select jsonb_build_object('ver_costos', v_costos,
    'unidades', coalesce(jsonb_agg(jsonb_build_object('vehiculo_id', ve.id, 'codigo', ve.codigo, 'placa', ve.placa, 'tipo', ve.tipo, 'centro_costo', ve.centro_costo,
        'por_km', ve.por_km, 'ots', coalesce(g.ots, 0), 'horas', coalesce(h.horas, 0), 'km', km.km,
        'repuestos', case when v_costos then g.rep end, 'terceros', case when v_costos then g.ter end, 'mano_obra', case when v_costos then g.mo end,
        'rescates', case when v_costos then round(coalesce(rs.costo, 0), 2) end,
        'total', case when v_costos then round(coalesce(g.tot, 0) + coalesce(rs.costo, 0), 2) end,
        'costo_km', case when v_costos and coalesce(km.km, 0) > 0 then round((coalesce(g.tot, 0) + coalesce(rs.costo, 0)) / km.km, 4) end)
      order by coalesce(g.tot, 0) + coalesce(rs.costo, 0) desc, ve.codigo) filter (where ve.por_km or g.ots > 0 or rs.costo > 0), '[]'))
    into r
    from veh ve left join g on g.vehiculo_id = ve.id left join h on h.vehiculo_id = ve.id left join km on km.id = ve.id left join rs on rs.vehiculo_id = ve.id;
  return r;
end $$;

-- ------------------------------------------------- Permisos de ejecución
grant execute on function registrar_envio_compra(uuid, date, text, uuid), registrar_factura_compra(uuid, jsonb), resolver_cambio_repuesto(uuid, boolean, text),
      guardar_rescate(jsonb), registrar_bitacora_rescate(uuid, text, text), despachar_rescate(jsonb), liquidar_rescate(uuid, jsonb), anular_repuesto_rescate(uuid, text),
      cerrar_rescate(uuid, jsonb), invitar_proveedores(uuid, uuid, uuid[], text, date), portal_inicio(), portal_cotizar(uuid, jsonb), portal_avance(uuid, text, text),
      portal_factura(uuid, jsonb), portal_proforma(jsonb), portal_anular_proforma(uuid, text), vincular_proforma(uuid, text, uuid, text), rechazar_proforma(uuid, text),
      resolver_factura_proveedor(uuid, boolean, text, text), pendiente_por_facturar(date, date) to authenticated;
revoke execute on function registrar_envio_compra(uuid, date, text, uuid), registrar_factura_compra(uuid, jsonb), resolver_cambio_repuesto(uuid, boolean, text),
       guardar_rescate(jsonb), registrar_bitacora_rescate(uuid, text, text), despachar_rescate(jsonb), liquidar_rescate(uuid, jsonb), anular_repuesto_rescate(uuid, text),
       cerrar_rescate(uuid, jsonb), invitar_proveedores(uuid, uuid, uuid[], text, date), portal_inicio(), portal_cotizar(uuid, jsonb), portal_avance(uuid, text, text),
       portal_factura(uuid, jsonb), portal_proforma(jsonb), portal_anular_proforma(uuid, text), vincular_proforma(uuid, text, uuid, text), rechazar_proforma(uuid, text),
       resolver_factura_proveedor(uuid, boolean, text, text), pendiente_por_facturar(date, date), _rescate(uuid), _invitacion_adjudicada(proveedor_invitaciones) from public, anon;

-- >>>>>>>>>>>>>>>>>>>> 022_fase10_caja_chica.sql
set client_min_messages = warning;
-- =====================================================================
-- 022 · Fase 10 · Caja chica (dentro de Compras)
--   - Fondo fijo ($300) con un responsable y un tope por gasto ($40):
--     lo que pase del tope queda por aprobar del maestro.
--   - Gastos con comprobante (factura con XML, nota de venta, recibo),
--     categoría (incluye Rescates) y, si se quiere, la unidad, OT o rescate.
--   - Repuestos e insumos comprados con caja chica ENTRAN al kardex y
--     después bodega los despacha (control de insumos).
--   - Vales: efectivo entregado a un técnico o chofer que rinde cuentas
--     con sus comprobantes y el vuelto.
--   - Reposición: liquidación de los gastos que aprueba el maestro y
--     contabilidad repone; la caja vuelve a su monto.
-- Se puede ejecutar más de una vez.
-- =====================================================================

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP'));

-- Categorías editables en Maestros → Listas
alter table listas_valores drop constraint if exists listas_valores_lista_check;
alter table listas_valores add constraint listas_valores_lista_check check (lista in ('causa_dano','motivo_imprevisto','motivo_no_realizado','motivo_descarte',
  'tipo_novedad_personal','checklist_calidad','motivo_llanta','kit_embrague','frenos','aceite','inyeccion','criterio','estado_compra','estado_herramienta','categoria_caja_chica'));
insert into listas_valores (lista, valor, orden)
select 'categoria_caja_chica', v, o from (values ('Repuestos menores', 1), ('Insumos', 2), ('Rescates', 3), ('Movilización', 4), ('Alimentación', 5), ('Trámites', 6), ('Otros', 7)) x(v, o)
 where not exists (select 1 from listas_valores where lista = 'categoria_caja_chica');

-- ------------------------------------------------- Tablas
create table if not exists cajas_chicas (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null unique,
  monto_fondo      numeric(10,2) not null default 300 check (monto_fondo > 0),
  tope_gasto       numeric(10,2) not null default 40 check (tope_gasto > 0),
  custodio_id      uuid references usuarios(id),
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
insert into cajas_chicas (nombre, monto_fondo, tope_gasto) select 'Caja chica', 300, 40 where not exists (select 1 from cajas_chicas);

create table if not exists caja_vales (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tecnico_id       uuid references tecnicos(id),
  conductor_id     uuid references conductores(id),
  entregado_a      text not null,
  monto            numeric(10,2) not null check (monto > 0),
  motivo           text not null,
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  rescate_id       uuid references rescates(id),
  estado           text not null default 'pendiente' check (estado in ('pendiente','liquidado')),
  vuelto           numeric(10,2) check (vuelto is null or vuelto >= 0),
  liquidado_en     timestamptz,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists caja_reposiciones (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  total            numeric(10,2) not null default 0,
  estado           text not null default 'por_aprobar' check (estado in ('por_aprobar','aprobada','repuesta')),
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  comprobante      text,
  repuesta_en      timestamptz,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);

create table if not exists caja_gastos (
  id               uuid primary key default gen_random_uuid(),
  caja_id          uuid not null references cajas_chicas(id),
  numero           text unique,
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  categoria        text not null,
  descripcion      text not null,
  proveedor        text,
  ruc              text,
  comprobante_tipo text not null default 'factura' check (comprobante_tipo in ('factura','nota_venta','recibo','otro')),
  comprobante_numero text,
  factura_xml      text,
  clave_acceso     text,
  subtotal         numeric(10,2),
  iva              numeric(10,2) not null default 0,
  total            numeric(10,2) not null check (total > 0),
  vale_id          uuid references caja_vales(id),
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  rescate_id       uuid references rescates(id),
  articulo_id      uuid references articulos(id),
  cantidad         numeric(14,3) check (cantidad is null or cantidad > 0),
  movimiento_id    uuid references movimientos_inventario(id),
  estado           text not null default 'registrado' check (estado in ('registrado','por_aprobar','aprobado','rechazado')),
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  comentario_aprobacion text,
  reposicion_id    uuid references caja_reposiciones(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((articulo_id is null) = (cantidad is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists caja_gastos_caja on caja_gastos (caja_id, fecha) where not anulado;

comment on table cajas_chicas is 'Caja chica: fondo fijo, tope por gasto (lo que pase queda por aprobar del maestro) y responsable.';
comment on table caja_gastos is 'Gastos pagados con caja chica, con su comprobante. Si es un repuesto o insumo (articulo_id), entra al kardex y después bodega lo despacha.';
comment on column caja_gastos.estado is 'registrado (dentro del tope) | por_aprobar (pasa el tope) | aprobado | rechazado (no se repone: el responsable lo justifica o devuelve).';
comment on column caja_gastos.vale_id is 'Si el gasto lo hizo alguien con un vale: es parte de su rendición de cuentas.';
comment on table caja_vales is 'Efectivo entregado a un técnico o chofer para comprar algo; rinde cuentas con los comprobantes (gastos) y el vuelto.';
comment on table caja_reposiciones is 'Liquidación de caja chica: gastos justificados que aprueba el maestro y contabilidad repone (comprobante).';

-- Entradas al kardex desde caja chica: solo se cambian desde Caja chica.
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates o Caja chica).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' else 'la caja chica' end;
  end if;
  return new;
end $$;

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['cajas_chicas','caja_vales','caja_gastos','caja_reposiciones'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''compras'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- ------------------------------------------------- Funciones
create or replace function _caja(p_id uuid) returns cajas_chicas
language plpgsql stable security definer set search_path = public as $$
declare c cajas_chicas;
begin
  select * into c from cajas_chicas where id = coalesce(p_id, (select id from cajas_chicas where activo order by creado_en limit 1));
  if c.id is null or not c.activo then raise exception 'Caja chica no encontrada.'; end if;
  return c;
end $$;

-- Saldo: fondo − gastos sin reponer (directos o de vales ya rendidos) − vales pendientes (su monto completo).
create or replace function saldo_caja(p_caja uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with c as (select * from cajas_chicas where id = p_caja),
  g as (select g.* from caja_gastos g left join caja_reposiciones r on r.id = g.reposicion_id left join caja_vales v on v.id = g.vale_id
         where g.caja_id = p_caja and not g.anulado and g.estado <> 'rechazado' and coalesce(r.estado, '') <> 'repuesta'
           and (g.vale_id is null or v.estado = 'liquidado')),
  vp as (select coalesce(sum(monto), 0) m, count(*) n from caja_vales where caja_id = p_caja and not anulado and estado = 'pendiente')
  select jsonb_build_object('fondo', c.monto_fondo, 'tope', c.tope_gasto,
    'por_reponer', (select coalesce(sum(total), 0) from g),
    'en_vales', vp.m, 'vales_pendientes', vp.n,
    'efectivo', c.monto_fondo - (select coalesce(sum(total), 0) from g) - vp.m,
    'por_aprobar', (select count(*) from caja_gastos where caja_id = p_caja and not anulado and estado = 'por_aprobar'),
    'en_reposicion', (select coalesce(sum(total), 0) from g where reposicion_id is not null))
  from c, vp
$$;

-- Gasto. p: { caja_id?, fecha, categoria, descripcion, proveedor, ruc, comprobante_tipo, comprobante_numero, xml, clave_acceso,
--             subtotal, iva, total, vale_id?, vehiculo_id?, orden_trabajo_id?, rescate_id?, articulo_id?, cantidad?, actualizar_costo? }
create or replace function registrar_gasto_caja(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; v caja_vales; s jsonb; g caja_gastos; v_total numeric := _num(p->>'total'); v_mov uuid; v_veh vehiculos;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  c := _caja(nullif(p->>'caja_id', '')::uuid);
  if coalesce(trim(p->>'descripcion'), '') = '' or coalesce(trim(p->>'categoria'), '') = '' then raise exception 'Escriba en qué se gastó y elija la categoría.'; end if;
  if coalesce(v_total, 0) <= 0 then raise exception 'Escriba el valor del gasto.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  if nullif(p->>'vale_id', '') is not null then
    select * into v from caja_vales where id = (p->>'vale_id')::uuid and caja_id = c.id and not anulado;
    if v.id is null or v.estado <> 'pendiente' then raise exception 'El vale no está pendiente.'; end if;
    if v_total + coalesce((select sum(total) from caja_gastos where vale_id = v.id and not anulado), 0) > v.monto then
      raise exception 'Los comprobantes del vale (%) no pueden pasar lo entregado ($%).', v.numero, v.monto;
    end if;
  else
    s := saldo_caja(c.id);
    if v_total > (s->>'efectivo')::numeric then raise exception 'No hay suficiente efectivo en caja: quedan $%. Pida la reposición.', s->>'efectivo'; end if;
  end if;
  if nullif(p->>'articulo_id', '') is not null and coalesce(_num(p->>'cantidad'), 0) <= 0 then raise exception 'Escriba la cantidad del repuesto o insumo que entra a bodega.'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then select vehiculo_id into v_veh.id from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid; end if;
  if nullif(p->>'rescate_id', '') is not null and v_veh.id is null then select vehiculo_id into v_veh.id from rescates where id = (p->>'rescate_id')::uuid; end if;
  insert into caja_gastos (caja_id, numero, fecha, categoria, descripcion, proveedor, ruc, comprobante_tipo, comprobante_numero, factura_xml, clave_acceso,
                           subtotal, iva, total, vale_id, vehiculo_id, orden_trabajo_id, rescate_id, articulo_id, cantidad, estado)
  values (c.id, siguiente_numero('GC'), v_fecha, trim(p->>'categoria'), trim(p->>'descripcion'), nullif(trim(p->>'proveedor'), ''), nullif(trim(p->>'ruc'), ''),
          coalesce(nullif(p->>'comprobante_tipo', ''), 'factura'), nullif(trim(p->>'comprobante_numero'), ''), nullif(p->>'xml', ''), nullif(trim(p->>'clave_acceso'), ''),
          _num(p->>'subtotal'), coalesce(_num(p->>'iva'), 0), v_total, v.id, coalesce(nullif(p->>'vehiculo_id', '')::uuid, v_veh.id, v.vehiculo_id),
          coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, v.orden_trabajo_id), coalesce(nullif(p->>'rescate_id', '')::uuid, v.rescate_id),
          nullif(p->>'articulo_id', '')::uuid, case when nullif(p->>'articulo_id', '') is not null then _num(p->>'cantidad') end,
          case when v_total > c.tope_gasto and not es_maestro() then 'por_aprobar' when v_total > c.tope_gasto then 'aprobado' else 'registrado' end)
  returning * into g;
  -- Repuesto o insumo: entra a bodega (después bodega lo despacha a la OT o al rescate)
  if g.articulo_id is not null then
    perform set_config('taller.caja', 'si', true);
    insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, observacion, origen)
    values (g.fecha, g.articulo_id, g.cantidad, 0, g.proveedor, g.comprobante_numero, 'Caja chica ' || g.numero || coalesce(' · ' || (select numero from ordenes_trabajo where id = g.orden_trabajo_id), ''), 'caja')
    returning id into v_mov;
    update caja_gastos set movimiento_id = v_mov where id = g.id;
    -- Costo: si el artículo no tiene costo se toma el de la compra (sin IVA); si ya tiene, solo lo cambia quien ve costos y lo pide.
    if coalesce((select costo from articulos_costos where articulo_id = g.articulo_id), 0) = 0
       or (coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos')) then
      insert into articulos_costos (articulo_id, costo) values (g.articulo_id, round(coalesce(g.subtotal, g.total) / g.cantidad, 4))
      on conflict (articulo_id) do update set costo = excluded.costo;
    end if;
  end if;
  return jsonb_build_object('id', g.id, 'numero', g.numero, 'estado', g.estado, 'entrada_kardex', v_mov is not null, 'saldo', saldo_caja(c.id));
end $$;

create or replace function resolver_gasto_caja(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
declare g caja_gastos;
begin
  if not es_maestro() then raise exception 'Los gastos que pasan el tope los aprueba el maestro.'; end if;
  select * into g from caja_gastos where id = p_id and not anulado for update;
  if g.id is null or g.estado <> 'por_aprobar' then raise exception 'El gasto no está esperando aprobación.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechaza.'; end if;
  update caja_gastos set estado = case when p_aprobar then 'aprobado' else 'rechazado' end, aprobado_por = usuario_actual(), aprobado_en = now(),
         comentario_aprobacion = nullif(trim(p_comentario), '') where id = g.id;
end $$;

create or replace function anular_gasto_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare g caja_gastos;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  select * into g from caja_gastos where id = p_id and not anulado;
  if g.id is null then raise exception 'Gasto no encontrado.'; end if;
  if g.reposicion_id is not null then raise exception 'El gasto ya está en la reposición %.', (select numero from caja_reposiciones where id = g.reposicion_id); end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if g.movimiento_id is not null then
    perform set_config('taller.caja', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Gasto de caja chica anulado: ' || trim(p_motivo) where id = g.movimiento_id;
  end if;
  update caja_gastos set anulado = true, anulado_motivo = trim(p_motivo) where id = g.id;
end $$;

-- Vale: efectivo que se entrega para comprar algo.
-- p: { caja_id?, tecnico_id?, conductor_id?, entregado_a?, monto, motivo, vehiculo_id?, orden_trabajo_id?, rescate_id? }
create or replace function entregar_vale_caja(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; s jsonb; v caja_vales; v_nombre text;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  c := _caja(nullif(p->>'caja_id', '')::uuid);
  if coalesce(_num(p->>'monto'), 0) <= 0 or coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el monto y para qué es el vale.'; end if;
  v_nombre := coalesce((select codigo || ' · ' || nombres from tecnicos where id = nullif(p->>'tecnico_id', '')::uuid),
                       (select nombres || ' ' || apellidos from conductores where id = nullif(p->>'conductor_id', '')::uuid), nullif(trim(p->>'entregado_a'), ''));
  if v_nombre is null then raise exception 'Elija a quién se entrega el vale.'; end if;
  s := saldo_caja(c.id);
  if _num(p->>'monto') > (s->>'efectivo')::numeric then raise exception 'No hay suficiente efectivo en caja: quedan $%.', s->>'efectivo'; end if;
  insert into caja_vales (caja_id, numero, tecnico_id, conductor_id, entregado_a, monto, motivo, vehiculo_id, orden_trabajo_id, rescate_id)
  values (c.id, siguiente_numero('VC'), nullif(p->>'tecnico_id', '')::uuid, nullif(p->>'conductor_id', '')::uuid, v_nombre, _num(p->>'monto'), trim(p->>'motivo'),
          nullif(p->>'vehiculo_id', '')::uuid, nullif(p->>'orden_trabajo_id', '')::uuid, nullif(p->>'rescate_id', '')::uuid)
  returning * into v;
  return jsonb_build_object('id', v.id, 'numero', v.numero, 'saldo', saldo_caja(c.id));
end $$;

-- Rendición del vale: con los comprobantes ya registrados (gastos con vale_id) y el vuelto, debe cuadrar con lo entregado.
create or replace function liquidar_vale_caja(p_id uuid, p_vuelto numeric) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v caja_vales; v_gastos numeric;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  select * into v from caja_vales where id = p_id and not anulado for update;
  if v.id is null or v.estado <> 'pendiente' then raise exception 'El vale no está pendiente.'; end if;
  select coalesce(sum(total), 0) into v_gastos from caja_gastos where vale_id = v.id and not anulado;
  if coalesce(p_vuelto, 0) < 0 then raise exception 'El vuelto no puede ser negativo.'; end if;
  if round(v_gastos + coalesce(p_vuelto, 0), 2) <> v.monto then
    raise exception 'No cuadra: comprobantes $% + vuelto $% = $%, y se entregaron $%.', v_gastos, coalesce(p_vuelto, 0), v_gastos + coalesce(p_vuelto, 0), v.monto;
  end if;
  update caja_vales set estado = 'liquidado', vuelto = coalesce(p_vuelto, 0), liquidado_en = now() where id = v.id;
  return jsonb_build_object('gastos', v_gastos, 'vuelto', coalesce(p_vuelto, 0), 'saldo', saldo_caja(v.caja_id));
end $$;

create or replace function anular_vale_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if exists (select 1 from caja_gastos where vale_id = p_id and not anulado) then raise exception 'El vale tiene comprobantes: anúlelos primero.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo (por ejemplo, devolvió todo el efectivo).'; end if;
  update caja_vales set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado = 'pendiente' and not anulado;
  if not found then raise exception 'Solo se anula un vale pendiente.'; end if;
end $$;

-- Reposición: junta los gastos justificados que no estén en otra reposición.
create or replace function generar_reposicion_caja(p_caja uuid default null, p_observacion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c cajas_chicas; r caja_reposiciones; n int;
begin
  if not tiene_permiso('compras') then raise exception 'La reposición la pide compras.'; end if;
  c := _caja(p_caja);
  if exists (select 1 from caja_gastos where caja_id = c.id and not anulado and estado = 'por_aprobar') then
    raise exception 'Hay gastos esperando la aprobación del maestro: resuélvalos antes de pedir la reposición.';
  end if;
  insert into caja_reposiciones (caja_id, numero, observacion) values (c.id, siguiente_numero('RP'), nullif(trim(p_observacion), '')) returning * into r;
  update caja_gastos g set reposicion_id = r.id
   where g.caja_id = c.id and not g.anulado and g.reposicion_id is null and g.estado in ('registrado','aprobado')
     and (g.vale_id is null or exists (select 1 from caja_vales v where v.id = g.vale_id and v.estado = 'liquidado'));
  get diagnostics n = row_count;
  if n = 0 then raise exception 'No hay gastos para reponer.'; end if;
  update caja_reposiciones set total = (select sum(total) from caja_gastos where reposicion_id = r.id) where id = r.id returning * into r;
  return jsonb_build_object('id', r.id, 'numero', r.numero, 'gastos', n, 'total', r.total);
end $$;

create or replace function aprobar_reposicion_caja(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La reposición la aprueba el maestro.'; end if;
  update caja_reposiciones set estado = 'aprobada', aprobado_por = usuario_actual(), aprobado_en = now() where id = p_id and estado = 'por_aprobar' and not anulado;
  if not found then raise exception 'La reposición no está por aprobar.'; end if;
end $$;

-- Contabilidad entregó el dinero: la caja vuelve a su monto.
create or replace function registrar_reposicion_caja(p_id uuid, p_comprobante text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r caja_reposiciones;
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if coalesce(trim(p_comprobante), '') = '' then raise exception 'Escriba el número del comprobante de la reposición.'; end if;
  update caja_reposiciones set estado = 'repuesta', comprobante = trim(p_comprobante), repuesta_en = now() where id = p_id and estado = 'aprobada' and not anulado returning * into r;
  if r.id is null then raise exception 'La reposición todavía no está aprobada por el maestro.'; end if;
  return saldo_caja(r.caja_id);
end $$;

create or replace function anular_reposicion_caja(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La caja chica la maneja compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update caja_reposiciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'repuesta' and not anulado;
  if not found then raise exception 'Solo se anula una reposición que no ha sido repuesta.'; end if;
  update caja_gastos set reposicion_id = null where reposicion_id = p_id;
end $$;

create or replace function configurar_caja(p_id uuid, p_monto numeric, p_tope numeric, p_custodio uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La caja chica la configura el maestro.'; end if;
  update cajas_chicas set monto_fondo = p_monto, tope_gasto = p_tope, custodio_id = p_custodio where id = p_id;
end $$;

-- ------------------------------------------------- Vistas
create or replace view v_caja_gastos as
select g.*, ve.codigo as vehiculo, o.numero as ot_numero, rs.numero as rescate_numero, a.codigo as articulo_codigo, a.nombre as articulo,
       vl.numero as vale_numero, vl.entregado_a as vale_de, rp.numero as reposicion_numero, rp.estado as reposicion_estado,
       uc.nombre_completo as registrado_por, ua.nombre_completo as aprobado_por_nombre
  from caja_gastos g left join vehiculos ve on ve.id = g.vehiculo_id left join ordenes_trabajo o on o.id = g.orden_trabajo_id
  left join rescates rs on rs.id = g.rescate_id left join articulos a on a.id = g.articulo_id left join caja_vales vl on vl.id = g.vale_id
  left join caja_reposiciones rp on rp.id = g.reposicion_id left join usuarios uc on uc.id = g.creado_por left join usuarios ua on ua.id = g.aprobado_por
 where (select tiene_permiso('compras'));
grant select on v_caja_gastos to authenticated;

-- Costo de la unidad: gastos de caja chica que no entraron a bodega (los repuestos cuentan cuando bodega los despacha).
create or replace view v_costo_caja as
select coalesce(g.vehiculo_id, o.vehiculo_id, r.vehiculo_id) as vehiculo_id, g.fecha, sum(g.total) as costo
  from caja_gastos g left join ordenes_trabajo o on o.id = g.orden_trabajo_id left join rescates r on r.id = g.rescate_id
 where not g.anulado and g.estado <> 'rechazado' and g.articulo_id is null and coalesce(g.vehiculo_id, o.vehiculo_id, r.vehiculo_id) is not null
 group by 1, 2;

-- Costo por km: suma también los gastos de caja chica de la unidad (junto a los de rescates).
create or replace view v_costo_rescates as
select r.vehiculo_id, (r.fecha_reporte at time zone 'America/Guayaquil')::date as fecha, sum(coalesce(x.usado, x.cantidad) * x.costo_unitario) as costo
  from rescates r join rescate_repuestos x on x.rescate_id = r.id and not x.anulado where not r.anulado group by 1, 2
union all
select vehiculo_id, fecha, costo from v_costo_caja;

grant execute on function saldo_caja(uuid), registrar_gasto_caja(jsonb), resolver_gasto_caja(uuid, boolean, text), anular_gasto_caja(uuid, text),
      entregar_vale_caja(jsonb), liquidar_vale_caja(uuid, numeric), anular_vale_caja(uuid, text), generar_reposicion_caja(uuid, text),
      aprobar_reposicion_caja(uuid), registrar_reposicion_caja(uuid, text), anular_reposicion_caja(uuid, text), configurar_caja(uuid, numeric, numeric, uuid) to authenticated;
revoke execute on function saldo_caja(uuid), registrar_gasto_caja(jsonb), resolver_gasto_caja(uuid, boolean, text), anular_gasto_caja(uuid, text),
       entregar_vale_caja(jsonb), liquidar_vale_caja(uuid, numeric), anular_vale_caja(uuid, text), generar_reposicion_caja(uuid, text),
       aprobar_reposicion_caja(uuid), registrar_reposicion_caja(uuid, text), anular_reposicion_caja(uuid, text), configurar_caja(uuid, numeric, numeric, uuid), _caja(uuid) from public, anon;

-- Significado de los campos (diccionario de datos)
comment on column cajas_chicas.monto_fondo is 'Monto fijo de la caja (la reposición la devuelve a este valor).';
comment on column cajas_chicas.tope_gasto is 'Valor máximo por gasto sin aprobación; más que esto lo aprueba el maestro.';
comment on column cajas_chicas.custodio_id is 'Responsable de la caja.';
comment on column caja_gastos.numero is 'GC-2026-00001.';
comment on column caja_gastos.categoria is 'Categoría (lista categoria_caja_chica: repuestos menores, insumos, rescates, movilización…).';
comment on column caja_gastos.comprobante_tipo is 'factura / nota_venta / recibo / otro.';
comment on column caja_gastos.factura_xml is 'XML de la factura electrónica del SRI, si se cargó.';
comment on column caja_gastos.articulo_id is 'Repuesto o insumo comprado: entra al kardex (movimiento_id) y después bodega lo despacha.';
comment on column caja_gastos.movimiento_id is 'Entrada al kardex (origen caja).';
comment on column caja_gastos.reposicion_id is 'Reposición (liquidación) en la que se incluyó.';
comment on column caja_gastos.vehiculo_id is 'Unidad a la que se carga el costo (también por la OT o el rescate).';
comment on column caja_vales.numero is 'VC-2026-00001.';
comment on column caja_vales.monto is 'Efectivo entregado.';
comment on column caja_vales.vuelto is 'Efectivo devuelto al rendir; comprobantes + vuelto = monto.';
comment on column caja_reposiciones.numero is 'RP-2026-00001.';
comment on column caja_reposiciones.estado is 'por_aprobar (maestro) → aprobada → repuesta (llegó el dinero).';
comment on column caja_reposiciones.comprobante is 'Número del egreso o transferencia con que se repuso la caja.';

-- >>>>>>>>>>>>>>>>>>>> 023_fase11.sql
set client_min_messages = warning;
-- =====================================================================
-- 023 · Fase 11
--   1. Rol "Líder de taller": los ojos del supervisor en un taller (mecánica o soldadura).
--      Asigna técnicos, registra trabajos, novedades e imprevistos (no los aprueba),
--      inspecciones y control de calidad, solo de SU taller. No abre ni cierra OT,
--      no maneja terceros, rescates, compras, costos, descuentos ni cambios de bodega.
--   2. Bodega de soldadura: bodega principal le transfiere insumos (salen del kardex)
--      y soldadura registra lo que usa (por OT o consumo general) y lo que devuelve.
--   3. Horas extras: se registran en Gestión de personal (recargo 50 % por defecto;
--      solo el maestro lo cambia) y el maestro las valida.
--   4. Nómina del taller (solo maestro): pisos por el indicador de tiempo estándar,
--      horas extras, incentivo nocturno, costo de la hora hombre y valor referencial
--      de los trabajos hechos en casa. Exporta para RRHH.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Líder de taller
alter table usuarios add column if not exists taller text;
alter table usuarios drop constraint if exists usuarios_taller_check;
alter table usuarios add constraint usuarios_taller_check check (taller is null or taller in ('mecanica','soldadura'));
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','supervisor','bodega','tecnico','compras','controlista','proveedor','lider_taller'));
alter table usuarios drop constraint if exists usuarios_lider_check;
alter table usuarios add constraint usuarios_lider_check check (rol <> 'lider_taller' or taller is not null) not valid;
comment on column usuarios.rol is 'maestro | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller (los ojos del supervisor en su taller).';
comment on column usuarios.taller is 'Solo para el líder de taller: mecanica o soldadura.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;

-- Taller del líder (null si el usuario no es líder de taller).
create or replace function taller_lider() returns text
language sql stable security definer set search_path = public as $$
  select taller from usuarios where id = usuario_actual() and activo and rol = 'lider_taller'
$$;
grant execute on function taller_lider() to authenticated;

-- Las reglas del líder se aplican en las tablas, así valen para cualquier pantalla o función.
create or replace function tg_lider_taller() returns trigger
language plpgsql security definer set search_path = public as $$
declare v text := taller_lider(); v_t text;
begin
  if v is null then return coalesce(new, old); end if;
  case tg_table_name
    when 'ordenes_trabajo' then raise exception 'El líder de taller no abre, cierra ni cambia datos de la OT: eso lo hace el supervisor.';
    when 'ot_terceros', 'ot_cotizaciones' then raise exception 'Los trabajos de terceros los maneja el supervisor.';
    when 'rescates', 'rescate_tecnicos' then raise exception 'Los rescates los asigna y cierra el supervisor.';
    when 'ot_trabajos' then
      if new.taller <> v or (tg_op = 'UPDATE' and old.taller <> v) then raise exception 'Usted solo registra trabajos de %.', v; end if;
    when 'ot_trabajo_tecnicos' then
      select taller into v_t from ot_trabajos where id = new.trabajo_id;
      if v_t <> v then raise exception 'Usted solo asigna técnicos a trabajos de %.', v; end if;
    when 'ot_imprevistos' then
      select taller into v_t from ot_trabajos where id = new.trabajo_id;
      if v_t <> v then raise exception 'Usted solo registra novedades de %.', v; end if;
      if tg_op = 'UPDATE' and new.estado is distinct from old.estado then raise exception 'Los imprevistos los aprueba el supervisor.'; end if;
    when 'ot_inspecciones' then
      select taller into v_t from sistemas where id = new.sistema_id;
      if v_t <> v then raise exception 'Usted solo inspecciona componentes de %.', v; end if;
    when 'ot_control_calidad' then
      if new.taller <> v then raise exception 'Usted solo hace el control de calidad de %.', v; end if;
    when 'llantas_registro' then
      if v <> 'mecanica' then raise exception 'Las llantas las registra mecánica.'; end if;
    else null;
  end case;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['ordenes_trabajo','ot_terceros','ot_cotizaciones','rescates','rescate_tecnicos','ot_trabajos','ot_trabajo_tecnicos','ot_imprevistos','ot_inspecciones','ot_control_calidad','llantas_registro'] loop
    execute format('drop trigger if exists t6_lider_taller on %I', t);
    execute format('create trigger t6_lider_taller before insert or update on %I for each row execute function tg_lider_taller()', t);
  end loop;
end $$;

-- ------------------------------------------------- 2. Bodega de soldadura
alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja','transferencia'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') or _permitido('transferencia') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja','transferencia') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates, Caja chica o Bodega de soldadura).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja','transferencia') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' when 'caja' then 'la caja chica' else 'la bodega de soldadura' end;
  end if;
  return new;
end $$;

create table if not exists bodega_soldadura (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tipo             text not null check (tipo in ('transferencia','consumo','devolucion')),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric(14,4) not null default 0,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  trabajo_id       uuid references ot_trabajos(id),
  tecnico_id       uuid references tecnicos(id),
  movimiento_id    uuid references movimientos_inventario(id),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (tipo = 'consumo' or (orden_trabajo_id is null and trabajo_id is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists bodega_soldadura_art on bodega_soldadura (articulo_id) where not anulado;
create index if not exists bodega_soldadura_ot on bodega_soldadura (orden_trabajo_id) where not anulado;
comment on table bodega_soldadura is 'Bodega del taller de soldadura: transferencias desde la bodega principal (salen del kardex), consumos (por OT o generales) y devoluciones (vuelven al kardex).';
comment on column bodega_soldadura.tipo is 'transferencia (entra desde bodega principal) | consumo (lo usó soldadura) | devolucion (vuelve a bodega principal).';
comment on column bodega_soldadura.costo_unitario is 'Costo del kardex al momento del movimiento (solo artículos CONTABLE).';
comment on column bodega_soldadura.orden_trabajo_id is 'Consumo para una OT: suma al costo de la OT. Vacío = consumo general del taller.';
comment on column bodega_soldadura.movimiento_id is 'Salida (transferencia) o entrada (devolución) en el kardex de la bodega principal.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function ve_bodega_soldadura() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or es_jefe() or taller_lider() = 'soldadura' $$;
alter table bodega_soldadura enable row level security;
drop policy if exists leer on bodega_soldadura;
create policy leer on bodega_soldadura for select to authenticated using ((select ve_bodega_soldadura()));
grant select on bodega_soldadura to authenticated;
revoke insert, update, delete on bodega_soldadura from authenticated;

create or replace function _saldo_soldadura(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when tipo = 'transferencia' then cantidad else -cantidad end), 0) from bodega_soldadura where articulo_id = p_art and not anulado
$$;
create or replace function _costo_kardex(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select case when a.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = a.id), 0) else 0 end from articulos a where a.id = p_art
$$;

-- Bodega principal → soldadura. p: { articulo_id, cantidad, fecha?, observacion? }
create or replace function transferir_a_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('bodega') then raise exception 'La transferencia la hace bodega principal.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if coalesce(v_saldo, 0) < v_c then raise exception 'Saldo insuficiente en bodega principal: hay % y se quiere transferir %.', coalesce(v_saldo, 0), v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, 0, v_c, 'Transferencia a bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'transferencia', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', _saldo_soldadura(v_art), 'saldo_principal', v_saldo - v_c);
end $$;

-- Soldadura registra lo usado. p: { articulo_id, cantidad, orden_trabajo_id?, trabajo_id?, tecnico_id?, fecha?, observacion? }
create or replace function consumir_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_id uuid; v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_tr ot_trabajos;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (taller_lider() = 'soldadura' or es_jefe()) then raise exception 'Lo usado en soldadura lo registra el líder de soldadura o el supervisor.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_soldadura(v_art);
  if v_s < v_c then raise exception 'Saldo insuficiente en la bodega de soldadura: hay % y se quiere usar %.', v_s, v_c; end if;
  if nullif(p->>'trabajo_id', '') is not null then
    select * into v_tr from ot_trabajos where id = (p->>'trabajo_id')::uuid and not anulado;
    if v_tr.id is null or v_tr.taller <> 'soldadura' then raise exception 'Elija un trabajo de soldadura.'; end if;
    v_ot := v_tr.orden_trabajo_id;
  end if;
  if v_ot is not null and not exists (select 1 from ordenes_trabajo where id = v_ot and not anulado and estado <> 'entregado') then
    raise exception 'La OT no está abierta.';
  end if;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, orden_trabajo_id, trabajo_id, tecnico_id, observacion)
  values (v_fecha, 'consumo', v_art, v_c, _costo_kardex(v_art), v_ot, v_tr.id, nullif(p->>'tecnico_id', '')::uuid, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', v_s - v_c);
end $$;

-- Soldadura devuelve a bodega principal (entra al kardex).
create or replace function devolver_de_soldadura(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not ve_bodega_soldadura() then raise exception 'No puede mover la bodega de soldadura.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_soldadura(v_art);
  if v_s < v_c then raise exception 'En la bodega de soldadura hay % y se quiere devolver %.', v_s, v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, v_c, 0, 'Devolución de bodega de soldadura' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_soldadura (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'devolucion', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_soldadura', v_s - v_c);
end $$;

create or replace function anular_mov_soldadura(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m bodega_soldadura;
begin
  select * into m from bodega_soldadura where id = p_id and not anulado for update;
  if m.id is null then raise exception 'Movimiento no encontrado.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if m.tipo = 'transferencia' and not tiene_permiso('bodega') then raise exception 'La transferencia la anula bodega.'; end if;
  if m.tipo <> 'transferencia' and not ve_bodega_soldadura() then raise exception 'No puede anular este movimiento.'; end if;
  if m.tipo = 'transferencia' and _saldo_soldadura(m.articulo_id) < m.cantidad then
    raise exception 'Ya se usó parte de esa transferencia: el saldo de soldadura quedaría negativo.';
  end if;
  if m.movimiento_id is not null then
    perform set_config('taller.transferencia', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Bodega de soldadura: ' || trim(p_motivo) where id = m.movimiento_id;
  end if;
  update bodega_soldadura set anulado = true, anulado_motivo = trim(p_motivo) where id = m.id;
end $$;

create or replace view v_bodega_soldadura as
select m.id, m.fecha, m.tipo, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.cantidad,
       case when (select tiene_permiso('ver_costos') or es_jefe()) then m.costo_unitario end as costo_unitario,
       m.orden_trabajo_id, o.numero as ot_numero, ve.codigo as vehiculo, m.trabajo_id, tr.intervencion_nombre as trabajo, m.tecnico_id, t.codigo as tecnico,
       m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from bodega_soldadura m join articulos a on a.id = m.articulo_id
  left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join vehiculos ve on ve.id = o.vehiculo_id
  left join ot_trabajos tr on tr.id = m.trabajo_id left join tecnicos t on t.id = m.tecnico_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_soldadura());
create or replace view v_saldos_soldadura as
select a.id as articulo_id, a.codigo, a.nombre,
       sum(case when m.tipo = 'transferencia' then m.cantidad else 0 end) as transferido,
       sum(case when m.tipo = 'consumo' then m.cantidad else 0 end) as consumido,
       sum(case when m.tipo = 'devolucion' then m.cantidad else 0 end) as devuelto,
       sum(case when m.tipo = 'transferencia' then m.cantidad else -m.cantidad end) as saldo
  from bodega_soldadura m join articulos a on a.id = m.articulo_id
 where not m.anulado and (select ve_bodega_soldadura())
 group by a.id, a.codigo, a.nombre;
grant select on v_bodega_soldadura, v_saldos_soldadura to authenticated;

-- Lo consumido para una OT suma al costo de la OT (repuestos de soldadura) y del trabajo.
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0), 2) as total
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bs on true
  left join lateral (
    select round(sum(case when t.taller = 'mecanica' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as mec,
           round(sum(case when t.taller = 'soldadura' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as sol
      from ot_terceros t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(case when tr.taller = 'mecanica' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as mec,
           round(sum(case when tr.taller = 'soldadura' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as sol,
           round(sum(case when tf.tarifa_hora is null then tt.horas else 0 end), 2) as sin_tarifa
      from ot_trabajos tr join ot_trabajo_tecnicos tt on tt.trabajo_id = tr.id and not tt.anulado
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tr.orden_trabajo_id = o.id and not tr.anulado and tr.estado <> 'no_realizado') mo on true
 where (select tiene_permiso('ver_costos'));

create or replace view v_costos_trabajo as
select tr.id as trabajo_id, tr.orden_trabajo_id, tr.taller,
       round(coalesce(r.v, 0) + coalesce(bs.v, 0), 2) as repuestos, coalesce(te.v, 0) as terceros, coalesce(mo.v, 0) as mano_obra,
       round(coalesce(r.v, 0) + coalesce(bs.v, 0) + coalesce(te.v, 0) + coalesce(mo.v, 0), 2) as total
  from ot_trabajos tr
  left join lateral (
    select round(sum((rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                     * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end), 2) as v
      from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.trabajo_id = tr.id and not rp.anulado) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.trabajo_id = tr.id and m.tipo = 'consumo' and not m.anulado) bs on true
  left join lateral (
    select round(sum(coalesce(t.factura_valor, t.monto_aprobado, 0)), 2) as v
      from ot_terceros t where t.trabajo_id = tr.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(tt.horas * coalesce(tf.tarifa_hora, 0)), 2) as v
      from ot_trabajo_tecnicos tt
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tt.trabajo_id = tr.id and not tt.anulado) mo on true
 where not tr.anulado and tr.estado <> 'no_realizado' and (select tiene_permiso('ver_costos'));

-- ------------------------------------------------- 3. Horas extras
insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('recargo_horas_extras', '50', 'numero', 'Recargo por defecto de las horas extras (%). Hoy siempre 50 %; el maestro puede marcar alguna al 100 %.'),
 ('nomina_piso0_pct', '100', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 0. Debajo queda solo la base.'),
 ('nomina_piso1_pct', '120', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 1.'),
 ('nomina_piso2_pct', '150', 'numero', 'Nómina: indicador (%) desde el que se gana el PISO 2.')
on conflict (clave) do nothing;

create table if not exists horas_extras (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null,
  tecnico_id       uuid not null references tecnicos(id),
  horas            numeric(5,2) not null check (horas > 0 and horas <= 16),
  recargo          integer not null default 50 check (recargo in (50, 100)),
  motivo           text not null,
  orden_trabajo_id uuid references ordenes_trabajo(id),
  estado           text not null default 'registrada' check (estado in ('registrada','validada','rechazada')),
  validado_por     uuid references usuarios(id),
  validado_en      timestamptz,
  comentario       text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists horas_extras_tec on horas_extras (tecnico_id, fecha) where not anulado;
comment on table horas_extras is 'Horas extras del personal del taller. Las registra Gestión de personal y las valida el maestro; solo las validadas entran a la nómina.';
comment on column horas_extras.recargo is '50 o 100 (%). Por defecto el parámetro recargo_horas_extras; solo el maestro lo cambia.';
comment on column horas_extras.estado is 'registrada → validada / rechazada (maestro).';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table horas_extras enable row level security;
drop policy if exists leer on horas_extras;
create policy leer on horas_extras for select to authenticated using ((select tiene_permiso('gestion_personal')) or tecnico_id = (select tecnico_actual()));
grant select on horas_extras to authenticated;
revoke insert, update, delete on horas_extras from authenticated;

-- p: { tecnico_id, fecha, horas, motivo, recargo?, orden_trabajo_id? }
create or replace function registrar_horas_extras(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_def int := parametro_num('recargo_horas_extras', 50)::int; v_rec int := coalesce(nullif(p->>'recargo', '')::int, v_def); v_id uuid;
        v_fecha date := (p->>'fecha')::date;
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Las horas extras se registran en Gestión de personal.'; end if;
  if v_rec <> v_def and not es_maestro() then raise exception 'Solo el maestro cambia el recargo de las horas extras (por defecto % %%).', v_def; end if;
  if v_fecha is null or v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'Elija una fecha que no sea futura.'; end if;
  if coalesce(_num(p->>'horas'), 0) <= 0 then raise exception 'Escriba las horas extras.'; end if;
  if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba el motivo (qué se hizo).'; end if;
  if mes_cerrado(v_fecha) then raise exception 'El mes de esa fecha ya está cerrado.'; end if;
  insert into horas_extras (fecha, tecnico_id, horas, recargo, motivo, orden_trabajo_id)
  values (v_fecha, (p->>'tecnico_id')::uuid, _num(p->>'horas'), v_rec, trim(p->>'motivo'), nullif(p->>'orden_trabajo_id', '')::uuid) returning id into v_id;
  return v_id;
end $$;

-- El maestro valida o rechaza; puede cambiar el recargo al validar.
create or replace function validar_horas_extras(p_ids uuid[], p_validar boolean, p_comentario text default null, p_recargo integer default null) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not es_maestro() then raise exception 'Las horas extras las valida el maestro.'; end if;
  if not p_validar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué se rechazan.'; end if;
  if p_recargo is not null and p_recargo not in (50, 100) then raise exception 'El recargo es 50 o 100 %%.'; end if;
  if exists (select 1 from horas_extras h join nomina_lineas l on l.tecnico_id = h.tecnico_id join nominas n2 on n2.id = l.nomina_id
              where h.id = any(p_ids) and n2.estado = 'cerrada' and not n2.anulado and h.fecha between n2.desde and n2.hasta) then
    raise exception 'Alguna de esas horas ya está en una nómina cerrada.';
  end if;
  update horas_extras set estado = case when p_validar then 'validada' else 'rechazada' end, recargo = coalesce(p_recargo, recargo),
         validado_por = usuario_actual(), validado_en = now(), comentario = nullif(trim(p_comentario), '')
   where id = any(p_ids) and not anulado;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function anular_horas_extras(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('gestion_personal') then raise exception 'Solo Gestión de personal.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update horas_extras set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado and (estado <> 'validada' or es_maestro());
  if not found then raise exception 'Una hora extra ya validada solo la anula el maestro.'; end if;
end $$;

-- Sugerencia: según la asistencia, quién salió después del fin de su turno (y no tiene horas extras registradas ese día).
create or replace function sugerir_horas_extras(p_desde date, p_hasta date) returns table (tecnico_id uuid, codigo text, nombres text, fecha date, turno text, fin_turno time, hora_salida time, horas numeric)
language sql stable security definer set search_path = public as $$
  select t.id, t.codigo, t.nombres, a.fecha, tu.nombre, tu.hora_fin, a.hora_salida,
         round(floor(extract(epoch from (a.hora_salida - tu.hora_fin)) / 900) / 4.0, 2)
    from asistencia a join tecnicos t on t.id = a.tecnico_id join turnos tu on tu.id = coalesce(a.turno_id, t.turno_id)
   where (select tiene_permiso('gestion_personal')) and a.fecha between p_desde and p_hasta
     and a.estado in ('presente','atraso') and a.hora_salida is not null and tu.hora_fin > tu.hora_inicio
     and a.hora_salida >= tu.hora_fin + interval '15 minutes'
     and not exists (select 1 from horas_extras h where h.tecnico_id = a.tecnico_id and h.fecha = a.fecha and not h.anulado)
   order by a.fecha desc, t.codigo
$$;

create or replace view v_horas_extras as
select h.*, t.codigo, t.nombres, t.especialidad, o.numero as ot_numero, uv.nombre_completo as validado_por_nombre, uc.nombre_completo as registrado_por
  from horas_extras h join tecnicos t on t.id = h.tecnico_id left join ordenes_trabajo o on o.id = h.orden_trabajo_id
  left join usuarios uv on uv.id = h.validado_por left join usuarios uc on uc.id = h.creado_por
 where (select tiene_permiso('gestion_personal')) or h.tecnico_id = (select tecnico_actual());
grant select on v_horas_extras to authenticated;

-- ------------------------------------------------- 4. Nómina (solo maestro)
create table if not exists tecnicos_nomina (
  id                 uuid primary key default gen_random_uuid(),
  tecnico_id         uuid not null unique references tecnicos(id),
  sueldo_base        numeric(10,2) not null default 0 check (sueldo_base >= 0),
  bono_piso0         numeric(10,2) not null default 0 check (bono_piso0 >= 0),
  bono_piso1         numeric(10,2) not null default 0 check (bono_piso1 >= 0),
  bono_piso2         numeric(10,2) not null default 0 check (bono_piso2 >= 0),
  incentivo_noche    numeric(10,2) not null default 0 check (incentivo_noche >= 0),
  aplica_bono        boolean not null default true,
  acta_herramientas  date,
  observacion        text,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
comment on table tecnicos_nomina is 'Esquema de pago variable de cada técnico (solo el maestro lo ve): base, bonos por piso, incentivo nocturno.';
comment on column tecnicos_nomina.bono_piso0 is 'Bonificación al llegar al PISO 0 (indicador ≥ 100 %).';
comment on column tecnicos_nomina.bono_piso1 is 'Se suma al piso 0 al llegar al PISO 1 (≥ 120 %).';
comment on column tecnicos_nomina.bono_piso2 is 'Se suma a los pisos 0 y 1 al llegar al PISO 2 (≥ 150 %).';
comment on column tecnicos_nomina.aplica_bono is 'No = solo base (no aplica el pago por producción).';

create table if not exists nominas (
  id                  uuid primary key default gen_random_uuid(),
  desde               date not null,
  hasta               date not null,
  titulo              text not null,
  estado              text not null default 'borrador' check (estado in ('borrador','cerrada')),
  piso0_pct           numeric(6,2) not null,
  piso1_pct           numeric(6,2) not null,
  piso2_pct           numeric(6,2) not null,
  cerrada_por         uuid references usuarios(id),
  cerrada_en          timestamptz,
  observacion         text,
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (hasta >= desde),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists nominas_periodo on nominas (desde, hasta) where not anulado;

create table if not exists nomina_lineas (
  id                  uuid primary key default gen_random_uuid(),
  nomina_id           uuid not null references nominas(id),
  tecnico_id          uuid not null references tecnicos(id),
  codigo              text,
  nombres             text,
  cargo               text,
  especialidad        text,
  fecha_ingreso       date,
  acta_herramientas   date,
  horas_presentes     numeric(8,2) not null default 0,
  horas_estandar      numeric(8,2) not null default 0,
  horas_imprevistos   numeric(8,2) not null default 0,
  indicador           numeric(6,1),
  piso_calculado      text not null,
  piso_manual         text check (piso_manual is null or piso_manual in ('BASE','PISO 0','PISO 1','PISO 2','NO APLICA')),
  piso_motivo         text,
  sueldo_base         numeric(10,2) not null default 0,
  variable            numeric(10,2) not null default 0,
  horas_extras_50     numeric(8,2) not null default 0,
  horas_extras_100    numeric(8,2) not null default 0,
  valor_hora          numeric(10,4) not null default 0,
  valor_horas_extras  numeric(10,2) not null default 0,
  incentivo_noche     numeric(10,2) not null default 0,
  ajuste              numeric(10,2) not null default 0,
  ajuste_motivo       text,
  total               numeric(10,2) not null default 0,
  observacion         text,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  unique (nomina_id, tecnico_id),
  check (piso_manual is null or coalesce(length(trim(piso_motivo)),0) > 0),
  check (ajuste = 0 or coalesce(length(trim(ajuste_motivo)),0) > 0)
);
comment on table nominas is 'Nómina del taller por período (24 a 23 por defecto). Borrador se recalcula; cerrada queda fija para RRHH.';
comment on table nomina_lineas is 'Una línea por técnico: indicador de tiempo estándar, piso, base, variable, horas extras validadas, incentivo, ajuste y total.';
comment on column nomina_lineas.indicador is '(horas estándar + imprevistos aprobados) ÷ horas presentes × 100. Es la misma utilización de los tableros.';
comment on column nomina_lineas.piso_manual is 'Piso marcado a mano por el maestro (con motivo); si está vacío vale el calculado.';
comment on column nomina_lineas.valor_hora is 'Sueldo base ÷ 30 ÷ 8 (como la hoja HE).';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['tecnicos_nomina','nominas','nomina_lineas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select es_maestro()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- p: { tecnico_id, sueldo_base, bono_piso0, bono_piso1, bono_piso2, incentivo_noche, aplica_bono, acta_herramientas, observacion }
create or replace function guardar_esquema_nomina(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  insert into tecnicos_nomina (tecnico_id, sueldo_base, bono_piso0, bono_piso1, bono_piso2, incentivo_noche, aplica_bono, acta_herramientas, observacion)
  values ((p->>'tecnico_id')::uuid, coalesce(_num(p->>'sueldo_base'), 0), coalesce(_num(p->>'bono_piso0'), 0), coalesce(_num(p->>'bono_piso1'), 0), coalesce(_num(p->>'bono_piso2'), 0),
          coalesce(_num(p->>'incentivo_noche'), 0), coalesce((p->>'aplica_bono')::boolean, true), nullif(p->>'acta_herramientas', '')::date, nullif(trim(p->>'observacion'), ''))
  on conflict (tecnico_id) do update set sueldo_base = excluded.sueldo_base, bono_piso0 = excluded.bono_piso0, bono_piso1 = excluded.bono_piso1, bono_piso2 = excluded.bono_piso2,
     incentivo_noche = excluded.incentivo_noche, aplica_bono = excluded.aplica_bono, acta_herramientas = excluded.acta_herramientas, observacion = excluded.observacion;
end $$;

create or replace function _piso(p_ind numeric, n nominas, p_aplica boolean) returns text
language sql immutable as $$
  select case when not p_aplica then 'NO APLICA' when p_ind is null or p_ind < n.piso0_pct then 'BASE'
              when p_ind < n.piso1_pct then 'PISO 0' when p_ind < n.piso2_pct then 'PISO 1' else 'PISO 2' end
$$;

-- Recalcula las líneas de una nómina en borrador (conserva lo que el maestro marcó a mano).
create or replace function _calcular_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  select * into n from nominas where id = p_id;
  insert into nomina_lineas (nomina_id, tecnico_id, piso_calculado)
  select n.id, t.id, 'BASE' from tecnicos t
   where t.activo and (exists (select 1 from tecnicos_nomina x where x.tecnico_id = t.id) or exists (select 1 from asistencia a where a.tecnico_id = t.id and a.fecha between n.desde and n.hasta))
  on conflict (nomina_id, tecnico_id) do nothing;
  update nomina_lineas l set codigo = t.codigo, nombres = t.nombres, cargo = t.cargo, especialidad = t.especialidad, fecha_ingreso = t.fecha_ingreso,
         acta_herramientas = x.acta_herramientas, horas_presentes = u.horas_presentes, horas_estandar = u.horas_estandar,
         horas_imprevistos = round(u.imprevistos_min / 60.0, 2), indicador = u.utilizacion,
         piso_calculado = _piso(u.utilizacion, n, coalesce(x.aplica_bono, true)),
         sueldo_base = coalesce(x.sueldo_base, 0), valor_hora = round(coalesce(x.sueldo_base, 0) / 30 / 8, 4),
         incentivo_noche = case when l.actualizado_en is null or l.incentivo_noche = 0 then coalesce(x.incentivo_noche, 0) else l.incentivo_noche end,
         horas_extras_50 = coalesce(h.h50, 0), horas_extras_100 = coalesce(h.h100, 0)
    from tecnicos t
    left join tecnicos_nomina x on x.tecnico_id = t.id
    left join lateral (select * from utilizacion_personal(n.desde, n.hasta) up where up.tecnico_id = t.id) u on true
    left join lateral (select sum(horas) filter (where recargo = 50) h50, sum(horas) filter (where recargo = 100) h100 from horas_extras
                        where tecnico_id = t.id and estado = 'validada' and not anulado and fecha between n.desde and n.hasta) h on true
   where l.nomina_id = n.id and t.id = l.tecnico_id;
  update nomina_lineas l set
         variable = case coalesce(l.piso_manual, l.piso_calculado) when 'PISO 0' then x.bono_piso0 when 'PISO 1' then x.bono_piso0 + x.bono_piso1
                         when 'PISO 2' then x.bono_piso0 + x.bono_piso1 + x.bono_piso2 else 0 end,
         valor_horas_extras = round(l.valor_hora * (l.horas_extras_50 * 1.5 + l.horas_extras_100 * 2), 2)
    from tecnicos_nomina x where x.tecnico_id = l.tecnico_id and l.nomina_id = n.id;
  update nomina_lineas set variable = 0, valor_horas_extras = 0 where nomina_id = n.id and not exists (select 1 from tecnicos_nomina x where x.tecnico_id = nomina_lineas.tecnico_id);
  update nomina_lineas set total = sueldo_base + variable + valor_horas_extras + incentivo_noche + ajuste where nomina_id = n.id;
end $$;

create or replace function generar_nomina(p_desde date, p_hasta date) returns uuid
language plpgsql security definer set search_path = public as $$
declare n nominas;
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  select * into n from nominas where desde = p_desde and hasta = p_hasta and not anulado;
  if n.id is null then
    insert into nominas (desde, hasta, titulo, piso0_pct, piso1_pct, piso2_pct)
    values (p_desde, p_hasta, 'Nómina del taller ' || to_char(p_desde, 'DD/MM/YYYY') || ' al ' || to_char(p_hasta, 'DD/MM/YYYY'),
            parametro_num('nomina_piso0_pct', 100), parametro_num('nomina_piso1_pct', 120), parametro_num('nomina_piso2_pct', 150)) returning * into n;
  elsif n.estado = 'cerrada' then raise exception 'La nómina de ese período ya está cerrada.';
  else
    update nominas set piso0_pct = parametro_num('nomina_piso0_pct', 100), piso1_pct = parametro_num('nomina_piso1_pct', 120), piso2_pct = parametro_num('nomina_piso2_pct', 150) where id = n.id;
  end if;
  perform _calcular_nomina(n.id);
  return n.id;
end $$;

-- p: { piso_manual?, piso_motivo?, incentivo_noche?, ajuste?, ajuste_motivo?, observacion? }
create or replace function editar_linea_nomina(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l nomina_lineas;
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  select * into l from nomina_lineas where id = p_id;
  if (select estado from nominas where id = l.nomina_id) <> 'borrador' then raise exception 'La nómina está cerrada.'; end if;
  update nomina_lineas set piso_manual = nullif(p->>'piso_manual', ''), piso_motivo = nullif(trim(p->>'piso_motivo'), ''),
         incentivo_noche = coalesce(_num(p->>'incentivo_noche'), 0), ajuste = coalesce(_num(p->>'ajuste'), 0),
         ajuste_motivo = nullif(trim(p->>'ajuste_motivo'), ''), observacion = nullif(trim(p->>'observacion'), '')
   where id = p_id;
  perform _calcular_nomina(l.nomina_id);
end $$;

create or replace function cerrar_nomina(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  if exists (select 1 from horas_extras h, nominas n where n.id = p_id and h.fecha between n.desde and n.hasta and h.estado = 'registrada' and not h.anulado) then
    raise exception 'Hay horas extras del período sin validar: valídelas o recháchelas antes de cerrar.';
  end if;
  perform _calcular_nomina(p_id);
  update nominas set estado = 'cerrada', cerrada_por = usuario_actual(), cerrada_en = now() where id = p_id and estado = 'borrador' and not anulado;
  if not found then raise exception 'La nómina no está en borrador.'; end if;
end $$;

create or replace function reabrir_nomina(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_maestro() then raise exception 'La nómina la maneja el maestro.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update nominas set estado = 'borrador', observacion = trim(coalesce(observacion || ' · ', '') || 'Reabierta: ' || trim(p_motivo)) where id = p_id and estado = 'cerrada';
  if not found then raise exception 'La nómina no está cerrada.'; end if;
end $$;

-- Resumen: totales, costo de la hora hombre y valor referencial de lo hecho en casa.
create or replace function resumen_nomina(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when es_maestro() then jsonb_build_object(
    'total', coalesce(sum(total), 0), 'base', coalesce(sum(sueldo_base), 0), 'variable', coalesce(sum(variable), 0),
    'horas_extras', coalesce(sum(valor_horas_extras), 0), 'incentivos', coalesce(sum(incentivo_noche), 0), 'ajustes', coalesce(sum(ajuste), 0),
    'horas_presentes', coalesce(sum(horas_presentes), 0), 'horas_estandar', coalesce(sum(horas_estandar), 0),
    'costo_hora_hombre', case when sum(horas_presentes) > 0 then round(sum(total) / sum(horas_presentes), 2) end,
    'valor_inhouse', case when sum(horas_presentes) > 0 then round(sum(horas_estandar) * sum(total) / sum(horas_presentes), 2) end,
    'por_taller', (select coalesce(jsonb_agg(jsonb_build_object('taller', especialidad, 'tecnicos', n, 'total', tot, 'horas_presentes', hp, 'horas_estandar', he,
                     'costo_hora_hombre', case when hp > 0 then round(tot / hp, 2) end, 'valor_inhouse', case when hp > 0 then round(he * tot / hp, 2) end)), '[]')
                     from (select especialidad, count(*) n, sum(total) tot, sum(horas_presentes) hp, sum(horas_estandar) he from nomina_lineas where nomina_id = p_id group by 1) x),
    'pisos', (select coalesce(jsonb_object_agg(p, c), '{}') from (select coalesce(piso_manual, piso_calculado) p, count(*) c from nomina_lineas where nomina_id = p_id group by 1) y))
  end from nomina_lineas where nomina_id = p_id
$$;

grant execute on function transferir_a_soldadura(jsonb), consumir_soldadura(jsonb), devolver_de_soldadura(jsonb), anular_mov_soldadura(uuid, text), ve_bodega_soldadura(),
      registrar_horas_extras(jsonb), validar_horas_extras(uuid[], boolean, text, integer), anular_horas_extras(uuid, text), sugerir_horas_extras(date, date),
      guardar_esquema_nomina(jsonb), generar_nomina(date, date), editar_linea_nomina(uuid, jsonb), cerrar_nomina(uuid), reabrir_nomina(uuid, text), resumen_nomina(uuid) to authenticated;
revoke execute on function transferir_a_soldadura(jsonb), consumir_soldadura(jsonb), devolver_de_soldadura(jsonb), anular_mov_soldadura(uuid, text),
       registrar_horas_extras(jsonb), validar_horas_extras(uuid[], boolean, text, integer), anular_horas_extras(uuid, text), sugerir_horas_extras(date, date),
       guardar_esquema_nomina(jsonb), generar_nomina(date, date), editar_linea_nomina(uuid, jsonb), cerrar_nomina(uuid), reabrir_nomina(uuid, text), resumen_nomina(uuid),
       _calcular_nomina(uuid), _saldo_soldadura(uuid), _costo_kardex(uuid) from public, anon;

-- >>>>>>>>>>>>>>>>>>>> 024_fase12.sql
set client_min_messages = warning;
-- =====================================================================
-- 024 · Fase 12
--   1. Roles: Gerente de mantenimiento (entre maestro y supervisor, no cambia Maestros) y Ventas.
--   2. Ventas de servicios de mantenimiento: líneas con margen objetivo y mínimo, cotizaciones
--      con repuestos del kardex y trabajos del catálogo, descuentos con aprobación, formato para facturación.
--   3. Flota: ficha del vehículo (tonelaje, bines), estado "Disponible para asignación",
--      tabla de parados dinámica con seguimiento, lucro cesante y revisión del jefe.
--   4. Cuadrilla: recorridos sobre las unidades sin chofer y no paradas, revisión en sitio y listado de listas.
--   5. Tablero de atención del día (automático con las OT) y llamados a taller.
--   6. Cartera por pagar: facturas de proveedores (XML), retenciones, criticidad A/B/C, plan de pagos.
-- Se puede ejecutar más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Roles y permisos
alter table usuarios drop constraint if exists usuarios_rol_check;
alter table usuarios add constraint usuarios_rol_check check (rol in ('maestro','gerente','supervisor','bodega','tecnico','compras','controlista','proveedor','lider_taller','ventas'));
alter table usuarios drop constraint if exists usuarios_permisos_extra_check;
alter table usuarios add constraint usuarios_permisos_extra_check
  check (permisos_extra <@ array['bodega','aprobar_ajustes','gestion_personal','ver_costos','editar_catalogos','compras','actas','aprobar_cambios_bodega','ventas','cartera']::text[]);
comment on column usuarios.rol is 'maestro | gerente (gerente de mantenimiento: todo menos cambiar Maestros, usuarios y parámetros) | supervisor | bodega | tecnico | compras | controlista | proveedor | lider_taller | ventas.';

create or replace function tiene_permiso(p_permiso text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((
    select u.rol = 'maestro'
        or p_permiso = any(u.permisos_extra)
        or (u.rol = 'gerente' and p_permiso in ('operar_ot','gestion_personal','actas','ver_costos','aprobar_cambios_bodega','ventas','cartera','bodega','compras'))
        or (u.rol = 'supervisor' and p_permiso in ('operar_ot','gestion_personal','actas'))
        or (u.rol = 'lider_taller' and p_permiso in ('operar_ot'))
        or (u.rol = 'bodega' and p_permiso in ('bodega'))
        or (u.rol = 'compras' and p_permiso in ('compras'))
        or (u.rol = 'controlista' and p_permiso in ('actas'))
        or (u.rol = 'ventas' and p_permiso in ('ventas'))
      from usuarios u where u.id = usuario_actual() and u.activo and u.rol <> 'proveedor'), false)
$$;
create or replace function es_jefe() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','gerente','supervisor'), false) $$;
-- Maestro o gerente: aprueban descuentos de ventas y planes de pago.
create or replace function es_gerencia() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(rol_actual() in ('maestro','gerente'), false) $$;
grant execute on function es_gerencia() to authenticated;

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP','CV','RV','PP'));

alter table listas_valores drop constraint if exists listas_valores_lista_check;
alter table listas_valores add constraint listas_valores_lista_check check (lista in ('causa_dano','motivo_imprevisto','motivo_no_realizado','motivo_descarte',
  'tipo_novedad_personal','checklist_calidad','motivo_llanta','kit_embrague','frenos','aceite','inyeccion','criterio','estado_compra','estado_herramienta','categoria_caja_chica',
  'area_parado','categoria_parado','locacion_taller','prioridad_flota'));
insert into listas_valores (lista, valor, orden)
select l, v, o from (values
  ('area_parado','PL PROPIAS',1),('area_parado','BODEGA',2),
  ('categoria_parado','MOTOR',1),('categoria_parado','TRANSMISIÓN',2),('categoria_parado','FRENOS',3),('categoria_parado','SUSPENSIÓN',4),('categoria_parado','INYECCIÓN',5),
  ('categoria_parado','SISTEMA ELÉCTRICO',6),('categoria_parado','CHASIS Y CARROCERÍA',7),('categoria_parado','SINIESTROS',8),('categoria_parado','OTROS',9),
  ('locacion_taller','DISTRILÓGICO',1),('locacion_taller','SOLDADURA',2),('locacion_taller','LAVADORA',3),('locacion_taller','PREDIO RRHH',4),('locacion_taller','BARRIO LINDO',5),
  ('locacion_taller','TALLER EXTERNO',6),('locacion_taller','UND EN VIAJE',7),
  ('prioridad_flota','PR. PESCA',1),('prioridad_flota','PR. DEMORA ATTE.',2)) x(l, v, o)
 where not exists (select 1 from listas_valores y where y.lista = x.l);

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('venta_iva_pct', '15', 'numero', 'Ventas: IVA de las cotizaciones (%).'),
 ('venta_validez_dias', '15', 'numero', 'Ventas: días de validez de una cotización.'),
 ('venta_costo_hora_mecanica', '0', 'numero', 'Ventas: costo de una hora de mano de obra de mecánica (USD). 0 = el promedio de las tarifas de los técnicos.'),
 ('venta_costo_hora_soldadura', '0', 'numero', 'Ventas: costo de una hora de mano de obra de soldadura (USD). 0 = el promedio de las tarifas de los técnicos.'),
 ('venta_redondeo', '0.05', 'numero', 'Ventas: los precios se redondean hacia arriba a este valor (USD).'),
 ('lucro_cesante_dia', '13.87', 'numero', 'Parados: lucro cesante por día de unidad parada (USD), si la unidad no tiene otro valor.'),
 ('agente_retencion_iva', 'si', 'texto', 'Cartera: si = la empresa retiene IVA a sus proveedores (contribuyente especial / agente de retención).')
on conflict (clave) do nothing;

-- ------------------------------------------------- 2. Ventas
alter table clientes add column if not exists tipo text not null default 'empresa';
alter table clientes drop constraint if exists clientes_tipo_check;
alter table clientes add constraint clientes_tipo_check check (tipo in ('empresa','particular'));
alter table clientes add column if not exists direccion text;
comment on column clientes.tipo is 'empresa (ej. renta de unidades) | particular (persona natural).';

create table if not exists lineas_venta (
  id               uuid primary key default gen_random_uuid(),
  codigo           text not null unique,
  nombre           text not null,
  tipo             text not null default 'articulo' check (tipo in ('articulo','mano_obra','externo','otro')),
  margen_objetivo  numeric(5,2) not null check (margen_objetivo >= 0 and margen_objetivo < 95),
  margen_minimo    numeric(5,2) not null check (margen_minimo >= 0 and margen_minimo < 95),
  palabras         text,
  orden            integer not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (margen_minimo <= margen_objetivo)
);
comment on table lineas_venta is 'Líneas de venta (repuestos, llantas, lubricantes, mano de obra…) con su margen objetivo y su margen mínimo sobre el precio de venta.';
comment on column lineas_venta.margen_objetivo is 'Margen sobre el PRECIO de venta: precio = costo ÷ (1 − margen). Con 30 %, un costo de $100 se vende a $142,86 (no a $130).';
comment on column lineas_venta.margen_minimo is 'Por debajo de este margen el descuento no se permite (dejaría de ser rentable).';
comment on column lineas_venta.palabras is 'Palabras del nombre del artículo para asignarlo solo a esta línea (separadas por coma).';
insert into lineas_venta (codigo, nombre, tipo, margen_objetivo, margen_minimo, palabras, orden) values
 ('REP', 'Repuestos', 'articulo', 30, 15, null, 1),
 ('LLA', 'Llantas', 'articulo', 18, 8, 'LLANTA,NEUMATICO,NEUMÁTICO,TUBO,DEFENSA', 2),
 ('LUB', 'Lubricantes', 'articulo', 30, 15, 'ACEITE,LUBRICANTE,GRASA,REFRIGERANTE,LIQUIDO DE FRENO,LÍQUIDO DE FRENO,ATF,VALVULINA', 3),
 ('FIL', 'Filtros', 'articulo', 35, 18, 'FILTRO', 4),
 ('INS', 'Insumos', 'articulo', 35, 15, 'ELECTRODO,LIJA,DISCO,PINTURA,THINNER,WAIPE,TEFLON,TEFLÓN,SILICON,SILICÓN,CINTA,BROCA,PERNO,TUERCA,ARANDELA,ABRAZADERA,AMARRA,GAS,OXIGENO,OXÍGENO', 5),
 ('MOM', 'Mano de obra mecánica', 'mano_obra', 45, 25, null, 6),
 ('MOS', 'Mano de obra soldadura', 'mano_obra', 45, 25, null, 7),
 ('EXT', 'Servicios externos', 'externo', 20, 10, null, 8),
 ('OTR', 'Otros', 'otro', 30, 15, null, 9)
on conflict (codigo) do nothing;

alter table articulos add column if not exists linea_venta_id uuid references lineas_venta(id);
comment on column articulos.linea_venta_id is 'Línea de venta del artículo (define su margen). Vacío = se asigna por palabras del nombre o Repuestos.';

-- Asigna la línea a los artículos sin línea según las palabras de cada línea.
create or replace function asignar_lineas_venta() returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if usuario_actual() is not null and not es_maestro() then raise exception 'Solo el maestro.'; end if;
  perform set_config('taller.importando', 'si', true);
  update articulos a set linea_venta_id = coalesce((
      select l.id from lineas_venta l, unnest(string_to_array(l.palabras, ',')) p
       where l.activo and l.tipo = 'articulo' and l.palabras is not null and upper(a.nombre) like '%' || upper(trim(p)) || '%'
       order by strpos(upper(a.nombre), upper(trim(p))), l.orden limit 1),  -- gana la palabra que aparece primero: "FILTRO DE ACEITE" es filtro
      (select id from lineas_venta where codigo = 'REP'))
   where a.linea_venta_id is null;
  get diagnostics n = row_count;
  return n;
end $$;
do $$ begin perform asignar_lineas_venta(); end $$;

create or replace function _redondeo_venta(p numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select case when coalesce(parametro_num('venta_redondeo', 0.05), 0) <= 0 then round(p, 2)
              else ceil(round(p, 6) / parametro_num('venta_redondeo', 0.05)) * parametro_num('venta_redondeo', 0.05) end
$$;
create or replace function _precio_con_margen(p_costo numeric, p_margen numeric) returns numeric
language sql stable security definer set search_path = public as $$ select _redondeo_venta(coalesce(p_costo, 0) / (1 - least(coalesce(p_margen, 0), 94) / 100.0)) $$;

-- Costo de la hora de mano de obra por taller (parámetro o promedio de las tarifas vigentes).
create or replace function costo_hora_venta(p_taller text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(parametro_num('venta_costo_hora_' || p_taller, 0), 0),
    (select round(avg(tf.tarifa_hora), 2) from tecnicos t
       join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = t.id and not x.anulado and x.vigente_desde <= current_date order by x.vigente_desde desc limit 1) tf on true
      where t.activo and (t.especialidad = p_taller or t.especialidad = 'ambas')), 0)
$$;

-- Precios de venta de los artículos (Ventas ve precio y precio mínimo; el costo solo quien ve costos).
create or replace view v_articulos_venta as
select a.id, a.codigo, a.nombre, a.tipo, l.id as linea_id, l.nombre as linea, s.saldo,
       _precio_con_margen(c.costo, l.margen_objetivo) as precio_lista, _precio_con_margen(c.costo, l.margen_minimo) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then c.costo end as costo, coalesce(c.costo, 0) > 0 as con_costo
  from articulos a
  left join lineas_venta l on l.id = coalesce(a.linea_venta_id, (select id from lineas_venta where codigo = 'REP'))
  left join articulos_costos c on c.articulo_id = a.id
  left join v_saldos_articulo s on s.id = a.id
 where not a.anulado and (select tiene_permiso('ventas') or es_jefe());
create or replace view v_trabajos_venta as
select i.id, s.taller, s.nombre as sistema, i.nombre, i.horas_estandar, l.id as linea_id, l.nombre as linea,
       _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_objetivo) as precio_lista,
       _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_minimo) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then round(i.horas_estandar * costo_hora_venta(s.taller), 2) end as costo
  from intervenciones i join sistemas s on s.id = i.sistema_id
  join lineas_venta l on l.codigo = case when s.taller = 'soldadura' then 'MOS' else 'MOM' end
 where i.activo and s.activo and (select tiene_permiso('ventas') or es_jefe());
grant select on v_articulos_venta, v_trabajos_venta to authenticated;

create table if not exists ventas_cotizaciones (
  id                 uuid primary key default gen_random_uuid(),
  numero             text unique,
  fecha              date not null default ((now() at time zone 'America/Guayaquil')::date),
  cliente_id         uuid not null references clientes(id),
  vehiculo_id        uuid references vehiculos(id),
  vehiculo_texto     text,
  contacto           text,
  validez_hasta      date,
  estado             text not null default 'borrador' check (estado in ('borrador','por_aprobar','enviada','aceptada','rechazada','facturada')),
  condiciones        text,
  observacion        text,
  iva_pct            numeric(5,2) not null default 15,
  subtotal_lista     numeric(12,2) not null default 0,
  descuento          numeric(12,2) not null default 0,
  subtotal           numeric(12,2) not null default 0,
  iva                numeric(12,2) not null default 0,
  total              numeric(12,2) not null default 0,
  costo              numeric(12,2) not null default 0,
  con_descuento      boolean not null default false,
  aprobado_por       uuid references usuarios(id),
  aprobado_en        timestamptz,
  comentario_aprobacion text,
  enviada_en         timestamptz,
  respuesta_en       timestamptz,
  motivo_rechazo     text,
  orden_trabajo_id   uuid references ordenes_trabajo(id),
  factura_numero     text,
  factura_fecha      date,
  vendedor_id        uuid references usuarios(id),
  anulado            boolean not null default false,
  anulado_motivo     text,
  anulado_por        uuid references usuarios(id),
  anulado_en         timestamptz,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id),
  check (vehiculo_id is not null or coalesce(trim(vehiculo_texto), '') <> ''),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists ventas_cotizacion_lineas (
  id                 uuid primary key default gen_random_uuid(),
  cotizacion_id      uuid not null references ventas_cotizaciones(id),
  orden              integer not null default 0,
  tipo               text not null check (tipo in ('articulo','trabajo','libre')),
  articulo_id        uuid references articulos(id),
  intervencion_id    uuid references intervenciones(id),
  linea_venta_id     uuid references lineas_venta(id),
  descripcion        text not null,
  cantidad           numeric(12,3) not null check (cantidad > 0),
  horas              numeric(8,2),
  costo_unitario     numeric(12,4) not null default 0,
  precio_lista       numeric(12,2) not null,
  precio_minimo      numeric(12,2) not null default 0,
  descuento_pct      numeric(5,2) not null default 0 check (descuento_pct >= 0 and descuento_pct < 100),
  precio_unitario    numeric(12,2) not null,
  subtotal           numeric(12,2) not null,
  creado_en          timestamptz not null default now(),
  creado_por         uuid references usuarios(id),
  actualizado_en     timestamptz,
  actualizado_por    uuid references usuarios(id)
);
create index if not exists ventas_lineas_cot on ventas_cotizacion_lineas (cotizacion_id);
comment on table ventas_cotizaciones is 'Cotizaciones de servicios de mantenimiento a clientes externos. borrador → (si hay descuento) por_aprobar → enviada → aceptada / rechazada → facturada (en Alpwin).';
comment on table ventas_cotizacion_lineas is 'Líneas: repuesto del kardex, trabajo del catálogo (horas × costo hora) o línea libre. El costo queda fijo al cotizar.';
comment on column ventas_cotizaciones.costo is 'Costo total de la cotización (solo lo ven quienes ven costos).';
comment on column ventas_cotizacion_lineas.precio_minimo is 'Precio con el margen mínimo de la línea: el descuento no puede bajar de aquí.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function ve_ventas() returns boolean language sql stable security definer set search_path = public as $$ select tiene_permiso('ventas') or es_jefe() $$;
do $$
declare t text;
begin
  foreach t in array array['lineas_venta','ventas_cotizaciones','ventas_cotizacion_lineas'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select ve_ventas()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on lineas_venta;
create policy escribir on lineas_venta for all to authenticated using ((select es_maestro())) with check ((select es_maestro()));
grant insert, update on lineas_venta to authenticated;
-- Ventas también registra clientes
drop policy if exists ventas_crea on clientes;
create policy ventas_crea on clientes for insert to authenticated with check ((select tiene_permiso('ventas')));
drop policy if exists ventas_edita on clientes;
create policy ventas_edita on clientes for update to authenticated using ((select tiene_permiso('ventas')));

-- Guarda la cotización completa (encabezado + líneas). Los precios los calcula la base.
-- p: { id?, cliente_id, vehiculo_id?, vehiculo_texto?, contacto?, condiciones?, observacion?,
--      lineas: [{ tipo, articulo_id?, intervencion_id?, descripcion?, cantidad, descuento_pct?, precio?, costo?, linea_venta_id? }] }
create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then raise exception 'La cotización ya fue enviada: para cambiarla, duplíquela.'; end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = 'borrador', aprobado_por = null, aprobado_en = null
     where id = c.id returning * into c;
    delete from ventas_cotizacion_lineas where cotizacion_id = c.id;
  else
    if nullif(p->>'cliente_id', '') is null then raise exception 'Elija el cliente.'; end if;
    insert into ventas_cotizaciones (numero, cliente_id, vehiculo_id, vehiculo_texto, contacto, condiciones, observacion, validez_hasta, iva_pct, vendedor_id)
    values (siguiente_numero('CV'), (p->>'cliente_id')::uuid, nullif(p->>'vehiculo_id', '')::uuid, nullif(trim(p->>'vehiculo_texto'), ''), nullif(trim(p->>'contacto'), ''),
            nullif(trim(p->>'condiciones'), ''), nullif(trim(p->>'observacion'), ''),
            (now() at time zone 'America/Guayaquil')::date + parametro_num('venta_validez_dias', 15)::int, v_iva, usuario_actual())
    returning * into c;
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]')) = 0 then raise exception 'Agregue al menos una línea.'; end if;
  for x in select * from jsonb_array_elements(p->'lineas') loop
    i := i + 1;
    v_cant := _num(x->>'cantidad'); v_desc := coalesce(_num(x->>'descuento_pct'), 0); v_horas := null; v_art := null; v_inv_id := null;
    if coalesce(v_cant, 0) <= 0 then raise exception 'Línea %: escriba la cantidad.', i; end if;
    if v_desc < 0 or v_desc >= 100 then raise exception 'Línea %: descuento no válido.', i; end if;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = (x->>'articulo_id')::uuid;
      if v_art.id is null then raise exception 'Línea %: artículo no encontrado.', i; end if;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      if v_costo <= 0 then raise exception 'Línea %: % no tiene costo en el kardex; pida a bodega que lo registre antes de cotizarlo.', i, v_art.nombre; end if;
      v_desc_txt := v_art.codigo || ' · ' || v_art.nombre;
    elsif x->>'tipo' = 'trabajo' then
      select i2.*, s.taller, s.nombre as sistema into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = (x->>'intervencion_id')::uuid;
      if v_inv.id is null then raise exception 'Línea %: trabajo no encontrado.', i; end if;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      v_horas := v_inv.horas_estandar; v_inv_id := v_inv.id;
      v_costo := round(v_inv.horas_estandar * costo_hora_venta(v_inv.taller), 4);
      if v_costo <= 0 then raise exception 'Falta el costo de la hora de %: póngalo en Maestros → Parámetros (venta_costo_hora_%) o en las tarifas de los técnicos.', v_inv.taller, v_inv.taller; end if;
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    if x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_l.margen_objetivo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := _precio_con_margen(v_costo, v_l.margen_minimo);
    end if;
    v_pu := round(v_lista * (1 - v_desc / 100), 2);
    if v_pu < v_min then
      raise exception 'Línea % (%): con % %% de descuento el precio ($%) queda debajo del mínimo rentable ($%). Descuento máximo: % %%.',
        i, v_desc_txt, v_desc, v_pu, v_min, floor((1 - v_min / v_lista) * 1000) / 10;
    end if;
    if v_desc > 0 then v_hay_desc := true; end if;
    insert into ventas_cotizacion_lineas (cotizacion_id, orden, tipo, articulo_id, intervencion_id, linea_venta_id, descripcion, cantidad, horas,
                                          costo_unitario, precio_lista, precio_minimo, descuento_pct, precio_unitario, subtotal)
    values (c.id, i, x->>'tipo', v_art.id, v_inv_id, v_l.id, coalesce(nullif(trim(x->>'descripcion'), ''), v_desc_txt), v_cant, v_horas,
            v_costo, v_lista, v_min, v_desc, v_pu, round(v_pu * v_cant, 2));
  end loop;
  update ventas_cotizaciones q set
         subtotal_lista = s.lista, descuento = s.lista - s.sub, subtotal = s.sub, iva = round(s.sub * q.iva_pct / 100, 2), total = s.sub + round(s.sub * q.iva_pct / 100, 2),
         costo = s.costo, con_descuento = v_hay_desc
    from (select round(sum(precio_lista * cantidad), 2) lista, sum(subtotal) sub, round(sum(costo_unitario * cantidad), 2) costo
            from ventas_cotizacion_lineas where cotizacion_id = c.id) s
   where q.id = c.id returning q.* into c;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

-- Enviar al cliente: sin descuento sale directo; con descuento queda por aprobar del maestro o gerente.
create or replace function enviar_cotizacion_venta(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones;
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null or c.estado <> 'borrador' then raise exception 'La cotización no está en borrador.'; end if;
  if c.con_descuento and not es_gerencia() then
    update ventas_cotizaciones set estado = 'por_aprobar' where id = c.id; return 'por_aprobar';
  end if;
  update ventas_cotizaciones set estado = 'enviada', enviada_en = now(),
         aprobado_por = case when c.con_descuento then usuario_actual() end, aprobado_en = case when c.con_descuento then now() end where id = c.id;
  return 'enviada';
end $$;

create or replace function aprobar_descuento_venta(p_id uuid, p_aprobar boolean, p_comentario text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'Los descuentos los aprueba el maestro o el gerente.'; end if;
  if not p_aprobar and coalesce(trim(p_comentario), '') = '' then raise exception 'Escriba por qué no se aprueba.'; end if;
  update ventas_cotizaciones set estado = case when p_aprobar then 'enviada' else 'borrador' end, enviada_en = case when p_aprobar then now() end,
         aprobado_por = case when p_aprobar then usuario_actual() end, aprobado_en = case when p_aprobar then now() end, comentario_aprobacion = nullif(trim(p_comentario), '')
   where id = p_id and estado = 'por_aprobar' and not anulado;
  if not found then raise exception 'La cotización no está esperando aprobación.'; end if;
end $$;

create or replace function responder_cotizacion_venta(p_id uuid, p_acepta boolean, p_motivo text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if not p_acepta and coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba por qué el cliente no aceptó (precio, tiempo, otro proveedor…).'; end if;
  update ventas_cotizaciones set estado = case when p_acepta then 'aceptada' else 'rechazada' end, respuesta_en = now(), motivo_rechazo = nullif(trim(p_motivo), '')
   where id = p_id and estado = 'enviada' and not anulado;
  if not found then raise exception 'La cotización no está enviada.'; end if;
end $$;

-- Facturación (otra área) emite la factura en Alpwin; aquí se registra el número. Opcional: la OT con la que se atendió.
create or replace function registrar_factura_venta(p_id uuid, p_numero text, p_fecha date, p_ot uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de la factura de Alpwin.'; end if;
  update ventas_cotizaciones set estado = 'facturada', factura_numero = trim(p_numero), factura_fecha = coalesce(p_fecha, current_date), orden_trabajo_id = coalesce(p_ot, orden_trabajo_id)
   where id = p_id and estado = 'aceptada' and not anulado;
  if not found then raise exception 'Solo se factura una cotización aceptada por el cliente.'; end if;
end $$;

create or replace function anular_cotizacion_venta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update ventas_cotizaciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'facturada' and not anulado;
  if not found then raise exception 'No se puede anular (ya facturada o no existe).'; end if;
end $$;

create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id
 where (select ve_ventas());
create or replace view v_ventas_lineas as
select l.id, l.cotizacion_id, l.orden, l.tipo, l.articulo_id, l.intervencion_id, l.linea_venta_id, lv.nombre as linea, l.descripcion, l.cantidad, l.horas,
       l.precio_lista, l.precio_minimo, l.descuento_pct, l.precio_unitario, l.subtotal,
       case when (select tiene_permiso('ver_costos')) then l.costo_unitario end as costo_unitario,
       round(case when l.precio_lista > 0 then (1 - l.precio_minimo / l.precio_lista) * 100 end, 1) as descuento_maximo_pct
  from ventas_cotizacion_lineas l left join lineas_venta lv on lv.id = l.linea_venta_id
 where (select ve_ventas());
grant select on v_ventas_cotizaciones, v_ventas_lineas to authenticated;

create or replace function tablero_ventas(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with q as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta)
  select case when ve_ventas() then jsonb_build_object(
    'cotizaciones', (select count(*) from q), 'cotizado', (select coalesce(sum(subtotal), 0) from q),
    'aceptadas', (select count(*) from q where estado in ('aceptada','facturada')), 'aceptado', (select coalesce(sum(subtotal), 0) from q where estado in ('aceptada','facturada')),
    'rechazadas', (select count(*) from q where estado = 'rechazada'),
    'por_aprobar', (select count(*) from ventas_cotizaciones where estado = 'por_aprobar' and not anulado),
    'por_facturar', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where estado = 'aceptada' and not anulado),
    'facturado', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado = 'facturada' and factura_fecha between p_desde and p_hasta),
    'margen_pct', case when tiene_permiso('ver_costos') then (select round((sum(subtotal) - sum(costo)) / nullif(sum(subtotal), 0) * 100, 1) from q where estado in ('aceptada','facturada')) end,
    'descuento', (select coalesce(sum(descuento), 0) from q),
    'por_cliente', (select coalesce(jsonb_agg(x order by x.cotizado desc), '[]') from (select cl.nombre as cliente, count(*) n, sum(q.subtotal) cotizado,
                     sum(q.subtotal) filter (where q.estado in ('aceptada','facturada')) aceptado from q join clientes cl on cl.id = q.cliente_id group by cl.nombre) x),
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;

-- ------------------------------------------------- 3. Flota: ficha, estado "disponible" y parados
alter table vehiculos add column if not exists tonelaje numeric(6,2);
alter table vehiculos add column if not exists capacidad_bines integer;
comment on column vehiculos.tonelaje is 'Capacidad de carga en toneladas.';
comment on column vehiculos.capacidad_bines is 'Capacidad en bines (contenedores).';
alter table vehiculos drop constraint if exists vehiculos_estado_check;
alter table vehiculos add constraint vehiculos_estado_check check (estado in ('activo','disponible','parado','venta','tramite'));
comment on column vehiculos.estado is 'activo (con chofer, en operación) | disponible (revisada por la cuadrilla, lista para asignación) | parado | venta | tramite.';

-- Al asignar chofer a una unidad disponible, pasa a activa.
create or replace function tg_vehiculo_asignado() returns trigger
language plpgsql as $$
begin
  if new.conductor_asignado_id is not null and old.conductor_asignado_id is null and new.estado = 'disponible' then new.estado := 'activo'; end if;
  return new;
end $$;
drop trigger if exists t4_vehiculo_asignado on vehiculos;
create trigger t4_vehiculo_asignado before update on vehiculos for each row execute function tg_vehiculo_asignado();

create table if not exists parados_tipos (
  id             uuid primary key default gen_random_uuid(),
  nombre         text not null unique,
  dias_estandar  integer not null default 5 check (dias_estandar > 0),
  orden          integer not null default 0,
  activo         boolean not null default true,
  creado_en      timestamptz not null default now(),
  creado_por     uuid references usuarios(id),
  actualizado_en timestamptz,
  actualizado_por uuid references usuarios(id)
);
insert into parados_tipos (nombre, dias_estandar, orden) values ('MISCELÁNEA', 5, 1), ('CATASTRÓFICO', 15, 2), ('SINIESTRO', 50, 3), ('TALLER EXTERNO', 15, 4)
on conflict (nombre) do nothing;
comment on table parados_tipos is 'Tipo de daño de una unidad parada y sus días estándar de reparación (para calcular el atraso).';

create table if not exists parados (
  id                    uuid primary key default gen_random_uuid(),
  vehiculo_id           uuid not null references vehiculos(id),
  orden_trabajo_id      uuid references ordenes_trabajo(id),
  area                  text,
  tipo_id               uuid not null references parados_tipos(id),
  categoria             text,
  turno                 text not null default 'dia' check (turno in ('dia','noche')),
  fecha_parada          date not null,
  pronostico_inicial    date,
  pronostico_actual     date,
  dias_estandar         integer not null,
  responsable           text,
  observacion           text,
  repuestos_faltantes   text,
  estimacion            numeric(12,2),
  taller_externo        text,
  lucro_dia             numeric(10,2),
  proyecto_lucro        boolean not null default false,
  revision_jd_1         date,
  revision_jd_2         date,
  observacion_jd        text,
  estado                text not null default 'parado' check (estado in ('parado','liberado')),
  fecha_salida          date,
  comentario_salida     text,
  origen                text not null default 'manual' check (origen in ('manual','cuadrilla','ot')),
  anulado               boolean not null default false,
  anulado_motivo        text,
  anulado_por           uuid references usuarios(id),
  anulado_en            timestamptz,
  creado_en             timestamptz not null default now(),
  creado_por            uuid references usuarios(id),
  actualizado_en        timestamptz,
  actualizado_por       uuid references usuarios(id),
  check (estado = 'parado' or fecha_salida is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists parados_un_abierto on parados (vehiculo_id) where estado = 'parado' and not anulado;
create table if not exists parados_seguimiento (
  id          uuid primary key default gen_random_uuid(),
  parado_id   uuid not null references parados(id),
  fecha_hora  timestamptz not null default now(),
  texto       text not null,
  automatico  boolean not null default false,
  creado_en   timestamptz not null default now(),
  creado_por  uuid references usuarios(id),
  actualizado_en timestamptz,
  actualizado_por uuid references usuarios(id)
);
comment on table parados is 'Tabla de parados: una fila por cada vez que una unidad queda parada, hasta que se libera. Días, atraso y lucro cesante se calculan solos.';
comment on column parados.pronostico_actual is 'Pronóstico de salida vigente; cada cambio queda en el seguimiento.';
comment on column parados.proyecto_lucro is 'Unidad en proyecto de lucro cesante (sección aparte en la tabla).';
comment on column parados.lucro_dia is 'Lucro cesante por día de esta unidad (vacío = parámetro lucro_cesante_dia).';
comment on table parados_seguimiento is 'Bitácora del parado: novedades, cambios de pronóstico y revisiones del jefe.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['parados_tipos','parados','parados_seguimiento'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on parados_tipos;
create policy escribir on parados_tipos for all to authenticated using ((select es_maestro())) with check ((select es_maestro()));
grant insert, update on parados_tipos to authenticated;

create or replace function puede_parados() returns boolean language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('actas') $$;

-- Alta o edición del parado. p: { id?, vehiculo_id, tipo_id, area, categoria, turno, fecha_parada, pronostico_inicial, pronostico_actual, dias_estandar,
--   responsable, observacion, repuestos_faltantes, estimacion, taller_externo, lucro_dia, proyecto_lucro, revision_jd_1, revision_jd_2, observacion_jd, orden_trabajo_id, seguimiento? }
create or replace function guardar_parado(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v parados; v_tipo parados_tipos; v_ot uuid; v_veh vehiculos;
begin
  if not puede_parados() then raise exception 'La tabla de parados la manejan el supervisor, el gerente y los controlistas.'; end if;
  select * into v_tipo from parados_tipos where id = nullif(p->>'tipo_id', '')::uuid;
  if v_tipo.id is null then raise exception 'Elija el tipo de daño.'; end if;
  if nullif(p->>'id', '') is null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
    if exists (select 1 from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado) then raise exception '% ya está en la tabla de parados.', v_veh.codigo; end if;
    select id into v_ot from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado order by fecha_apertura desc limit 1;
    insert into parados (vehiculo_id, orden_trabajo_id, area, tipo_id, categoria, turno, fecha_parada, pronostico_inicial, pronostico_actual, dias_estandar, responsable, observacion,
                         repuestos_faltantes, estimacion, taller_externo, lucro_dia, proyecto_lucro, origen)
    values (v_veh.id, coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, v_ot), nullif(trim(p->>'area'), ''), v_tipo.id, nullif(trim(p->>'categoria'), ''), coalesce(nullif(p->>'turno', ''), 'dia'),
            coalesce(nullif(p->>'fecha_parada', '')::date, (now() at time zone 'America/Guayaquil')::date),
            nullif(p->>'pronostico_inicial', '')::date, coalesce(nullif(p->>'pronostico_actual', '')::date, nullif(p->>'pronostico_inicial', '')::date),
            coalesce(nullif(p->>'dias_estandar', '')::int, v_tipo.dias_estandar), nullif(trim(p->>'responsable'), ''), nullif(trim(p->>'observacion'), ''),
            nullif(trim(p->>'repuestos_faltantes'), ''), _num(p->>'estimacion'), nullif(trim(p->>'taller_externo'), ''), _num(p->>'lucro_dia'),
            coalesce((p->>'proyecto_lucro')::boolean, false), coalesce(nullif(p->>'origen', ''), 'manual'))
    returning * into v;
    update vehiculos set estado = 'parado', estado_desde = v.fecha_parada where id = v.vehiculo_id and estado <> 'parado';
    insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Entra a la tabla de parados' || coalesce(': ' || v.observacion, ''), true);
  else
    select * into v from parados where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Registro no encontrado.'; end if;
    if nullif(p->>'pronostico_actual', '')::date is distinct from v.pronostico_actual then
      insert into parados_seguimiento (parado_id, texto, automatico)
      values (v.id, 'Pronóstico de salida: ' || coalesce(to_char(v.pronostico_actual, 'DD/MM/YYYY'), 'sin fecha') || ' → ' || coalesce(to_char(nullif(p->>'pronostico_actual', '')::date, 'DD/MM/YYYY'), 'POR DEFINIR'), true);
    end if;
    update parados set area = nullif(trim(p->>'area'), ''), tipo_id = v_tipo.id, categoria = nullif(trim(p->>'categoria'), ''), turno = coalesce(nullif(p->>'turno', ''), turno),
           fecha_parada = coalesce(nullif(p->>'fecha_parada', '')::date, fecha_parada), pronostico_inicial = nullif(p->>'pronostico_inicial', '')::date,
           pronostico_actual = nullif(p->>'pronostico_actual', '')::date, dias_estandar = coalesce(nullif(p->>'dias_estandar', '')::int, dias_estandar),
           responsable = nullif(trim(p->>'responsable'), ''), observacion = nullif(trim(p->>'observacion'), ''), repuestos_faltantes = nullif(trim(p->>'repuestos_faltantes'), ''),
           estimacion = _num(p->>'estimacion'), taller_externo = nullif(trim(p->>'taller_externo'), ''), lucro_dia = _num(p->>'lucro_dia'),
           proyecto_lucro = coalesce((p->>'proyecto_lucro')::boolean, proyecto_lucro), revision_jd_1 = nullif(p->>'revision_jd_1', '')::date,
           revision_jd_2 = nullif(p->>'revision_jd_2', '')::date, observacion_jd = nullif(trim(p->>'observacion_jd'), ''),
           orden_trabajo_id = coalesce(nullif(p->>'orden_trabajo_id', '')::uuid, orden_trabajo_id)
     where id = v.id;
  end if;
  if coalesce(trim(p->>'seguimiento'), '') <> '' then insert into parados_seguimiento (parado_id, texto) values (v.id, trim(p->>'seguimiento')); end if;
  return v.id;
end $$;

create or replace function seguimiento_parado(p_id uuid, p_texto text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  if coalesce(trim(p_texto), '') = '' then raise exception 'Escriba el seguimiento.'; end if;
  insert into parados_seguimiento (parado_id, texto) values (p_id, trim(p_texto));
end $$;

-- Sale de la tabla de parados: la unidad queda activa (si tiene chofer) o disponible para asignación.
create or replace function liberar_parado(p_id uuid, p_comentario text default null, p_fecha date default null) returns void
language plpgsql security definer set search_path = public as $$
declare v parados;
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  update parados set estado = 'liberado', fecha_salida = coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date), comentario_salida = nullif(trim(p_comentario), '')
   where id = p_id and estado = 'parado' and not anulado returning * into v;
  if v.id is null then raise exception 'La unidad no está parada.'; end if;
  insert into parados_seguimiento (parado_id, texto, automatico) values (v.id, 'Sale de parados' || coalesce(': ' || nullif(trim(p_comentario), ''), ''), true);
  update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end, estado_desde = v.fecha_salida
   where id = v.vehiculo_id and estado = 'parado';
end $$;

create or replace function anular_parado(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v parados;
begin
  if not es_jefe() then raise exception 'Lo anula el supervisor o el gerente.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update parados set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado returning * into v;
  if v.id is null then raise exception 'Registro no encontrado.'; end if;
  if v.estado = 'parado' then update vehiculos set estado = case when conductor_asignado_id is not null then 'activo' else 'disponible' end where id = v.vehiculo_id and estado = 'parado'; end if;
end $$;

create or replace view v_parados as
select p.id, p.vehiculo_id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo_vehiculo,
       p.area, p.tipo_id, pt.nombre as tipo_dano, p.categoria, p.turno, p.fecha_parada, p.pronostico_inicial, p.pronostico_actual, p.dias_estandar,
       (coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) as dias_parado,
       (coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) - p.dias_estandar as atraso,
       case when p.pronostico_actual is null then null else p.pronostico_actual - (now() at time zone 'America/Guayaquil')::date end as dias_para_salida,
       p.responsable, p.observacion, p.repuestos_faltantes, p.estimacion, p.taller_externo, coalesce(p.lucro_dia, parametro_num('lucro_cesante_dia', 0)) as lucro_dia,
       round((coalesce(p.fecha_salida, (now() at time zone 'America/Guayaquil')::date) - p.fecha_parada) * coalesce(p.lucro_dia, parametro_num('lucro_cesante_dia', 0)), 2) as lucro_cesante,
       p.proyecto_lucro, p.revision_jd_1, p.revision_jd_2, p.observacion_jd, p.estado, p.fecha_salida, p.comentario_salida, p.origen,
       p.orden_trabajo_id, o.numero as ot_numero, o.estado as ot_estado,
       (select string_agg(cl.descripcion, '; ') from compras_solicitudes cs join compras_lineas cl on cl.solicitud_id = cs.id
         where cs.orden_trabajo_id = p.orden_trabajo_id and not cs.anulado and cs.estado not in ('recibido','facturado')) as compras_pendientes,
       (select s.texto from parados_seguimiento s where s.parado_id = p.id order by s.fecha_hora desc limit 1) as ultimo_seguimiento,
       (select s.fecha_hora from parados_seguimiento s where s.parado_id = p.id order by s.fecha_hora desc limit 1) as ultimo_seguimiento_en,
       p.anulado, p.creado_en
  from parados p join vehiculos ve on ve.id = p.vehiculo_id left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  join parados_tipos pt on pt.id = p.tipo_id left join ordenes_trabajo o on o.id = p.orden_trabajo_id
 where (select rol_actual()) is not null;
grant select on v_parados to authenticated;

-- Ficha completa del vehículo.
create or replace function ficha_vehiculo(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v vehiculos; r jsonb; c boolean := tiene_permiso('ver_costos');
begin
  if rol_actual() is null then raise exception 'Sin permiso.'; end if;
  select * into v from vehiculos where id = p_id;
  if v.id is null then raise exception 'Vehículo no encontrado.'; end if;
  select jsonb_build_object(
    'vehiculo', to_jsonb(v) || jsonb_build_object('tipo', tv.nombre, 'unidad_medida', tv.unidad_medida, 'configuracion', ce.nombre, 'cliente', cl.nombre, 'centro_costo', cc.codigo || ' · ' || cc.nombre,
                  'conductor', co.nombres || ' ' || co.apellidos, 'conductor_telefono', co.telefono, 'conductor_cedula', co.cedula),
    'ots', (select coalesce(jsonb_agg(x order by x.fecha_apertura desc), '[]') from (select o.id, o.numero, o.fecha_apertura, o.fecha_cierre, o.estado, o.motivo_ingreso, o.falla_reportada, o.lectura,
               (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado) trabajos,
               case when c then (select total from v_ot_costos k where k.orden_trabajo_id = o.id) end costo
             from ordenes_trabajo o where o.vehiculo_id = v.id and not o.anulado order by o.fecha_apertura desc limit 30) x),
    'parados', (select coalesce(jsonb_agg(x order by x.fecha_parada desc), '[]') from (select id, fecha_parada, fecha_salida, tipo_dano, categoria, dias_parado, observacion, estado, lucro_cesante
               from v_parados where vehiculo_id = v.id and not anulado limit 20) x),
    'estados', (select coalesce(jsonb_agg(x order by x.desde desc), '[]') from (select estado, desde, hasta from historial_estados_vehiculo where vehiculo_id = v.id order by desde desc limit 20) x),
    'revisiones', (select coalesce(jsonb_agg(x order by x.fecha_hora desc), '[]') from (select r2.id, r2.fecha_hora, r2.resultado, r2.observacion, u.nombre_completo as por
               from cuadrilla_revisiones r2 left join usuarios u on u.id = r2.creado_por where r2.vehiculo_id = v.id and not r2.anulado order by r2.fecha_hora desc limit 10) x),
    'actas', (select coalesce(jsonb_agg(x order by x.fecha_hora desc), '[]') from (select id, tipo, numero, fecha_hora, conductor, motivo from v_actas where vehiculo_id = v.id and not anulado order by fecha_hora desc limit 10) x),
    'resumen', jsonb_build_object('ot_total', (select count(*) from ordenes_trabajo where vehiculo_id = v.id and not anulado),
               'dias_parado_12m', (select coalesce(sum(dias_parado), 0) from v_parados where vehiculo_id = v.id and not anulado and fecha_parada >= current_date - 365),
               'costo_12m', case when c then (select coalesce(sum(k.total), 0) from v_ot_costos k join ordenes_trabajo o on o.id = k.orden_trabajo_id where o.vehiculo_id = v.id and not o.anulado and o.fecha_apertura >= now() - interval '365 days') end))
  into r
  from tipos_vehiculo tv left join configuraciones_ejes ce on ce.id = v.configuracion_ejes_id left join clientes cl on cl.id = v.cliente_id
  left join centros_costo cc on cc.id = v.centro_costo_id left join conductores co on co.id = v.conductor_asignado_id
  where tv.id = v.tipo_vehiculo_id;
  return r;
end $$;

-- ------------------------------------------------- 4. Cuadrilla
create table if not exists cuadrilla_recorridos (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  lugar            text,
  integrantes      text,
  observacion      text,
  estado           text not null default 'abierto' check (estado in ('abierto','cerrado')),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists cuadrilla_recorrido_unidades (
  id               uuid primary key default gen_random_uuid(),
  recorrido_id     uuid not null references cuadrilla_recorridos(id),
  vehiculo_id      uuid not null references vehiculos(id),
  orden            integer not null default 0,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (recorrido_id, vehiculo_id)
);
create table if not exists cuadrilla_revisiones (
  id               uuid primary key default gen_random_uuid(),
  id_local         uuid unique,
  recorrido_id     uuid references cuadrilla_recorridos(id),
  vehiculo_id      uuid not null references vehiculos(id),
  fecha_hora       timestamptz not null default now(),
  lugar            text,
  lectura          numeric(10,1),
  combustible      text,
  checklist        jsonb not null default '[]',
  llantas          jsonb not null default '[]',
  danos            jsonb not null default '[]',
  resultado        text not null check (resultado in ('lista','observaciones','no_apta')),
  observacion      text,
  parado_id        uuid references parados(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (resultado = 'lista' or coalesce(trim(observacion), '') <> ''),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
comment on table cuadrilla_recorridos is 'Recorrido de la cuadrilla de controlistas para revisar en sitio las unidades sin chofer y no paradas.';
comment on table cuadrilla_revisiones is 'Revisión en sitio (la misma del acta: accesorios, llantas, daños). Lista → la unidad queda Disponible para asignación; No apta → entra a la tabla de parados.';
comment on column cuadrilla_revisiones.resultado is 'lista (para asignación) | observaciones (se puede asignar, con novedades) | no_apta (entra a parados).';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['cuadrilla_recorridos','cuadrilla_recorrido_unidades','cuadrilla_revisiones'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select puede_parados()))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;

-- Unidades por atacar: sin chofer, que no estén paradas, en venta ni en trámite.
create or replace view v_cuadrilla_pendientes as
select ve.id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca, tv.nombre as tipo, ve.estado, ve.estado_desde,
       ve.tonelaje, ve.capacidad_bines, r.fecha_hora as ultima_revision, r.resultado as ultimo_resultado, r.observacion as ultima_observacion,
       exists (select 1 from ordenes_trabajo o where o.vehiculo_id = ve.id and o.estado <> 'entregado' and not o.anulado) as en_taller,
       (select rc.fecha from cuadrilla_recorrido_unidades ru join cuadrilla_recorridos rc on rc.id = ru.recorrido_id
         where ru.vehiculo_id = ve.id and rc.estado = 'abierto' and not rc.anulado order by rc.fecha desc limit 1) as en_recorrido
  from vehiculos ve left join tipos_vehiculo tv on tv.id = ve.tipo_vehiculo_id
  left join lateral (select * from cuadrilla_revisiones x where x.vehiculo_id = ve.id and not x.anulado order by x.fecha_hora desc limit 1) r on true
 where ve.conductor_asignado_id is null and ve.estado in ('activo','disponible') and ve.propiedad = 'propio' and (select puede_parados());
grant select on v_cuadrilla_pendientes to authenticated;

create or replace function crear_recorrido(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; x text; i int := 0;
begin
  if not es_jefe() then raise exception 'El recorrido lo arma el supervisor con los controlistas.'; end if;
  if jsonb_array_length(coalesce(p->'vehiculos', '[]')) = 0 then raise exception 'Elija las unidades del recorrido.'; end if;
  insert into cuadrilla_recorridos (fecha, lugar, integrantes, observacion)
  values (coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), nullif(trim(p->>'lugar'), ''), nullif(trim(p->>'integrantes'), ''), nullif(trim(p->>'observacion'), ''))
  returning id into v_id;
  for x in select * from jsonb_array_elements_text(p->'vehiculos') loop
    i := i + 1; insert into cuadrilla_recorrido_unidades (recorrido_id, vehiculo_id, orden) values (v_id, x::uuid, i) on conflict do nothing;
  end loop;
  return v_id;
end $$;
create or replace function cerrar_recorrido(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_parados() then raise exception 'Sin permiso.'; end if;
  update cuadrilla_recorridos set estado = 'cerrado' where id = p_id and estado = 'abierto';
end $$;

-- Revisión en sitio. p: { id_local, recorrido_id?, vehiculo_id, fecha_hora?, lugar?, lectura?, combustible?, checklist, llantas, danos, resultado, observacion,
--                         parado: { tipo_id, categoria, repuestos_faltantes } (si no_apta) }
create or replace function registrar_revision_cuadrilla(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r cuadrilla_revisiones; v_veh vehiculos; v_par uuid; v_lect numeric := _num(p->>'lectura');
begin
  if not puede_parados() then raise exception 'La revisión la hace la cuadrilla de controlistas.'; end if;
  select * into r from cuadrilla_revisiones where id_local = nullif(p->>'id_local', '')::uuid;
  if r.id is not null then return jsonb_build_object('id', r.id, 'repetida', true, 'resultado', r.resultado); end if;
  select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
  if v_veh.id is null then raise exception 'Elija la unidad.'; end if;
  if p->>'resultado' not in ('lista','observaciones','no_apta') then raise exception 'Elija el resultado de la revisión.'; end if;
  if p->>'resultado' <> 'lista' and coalesce(trim(p->>'observacion'), '') = '' then raise exception 'Escriba qué novedades tiene la unidad.'; end if;
  if v_lect is not null and v_lect < v_veh.lectura_actual then raise exception 'La lectura es menor a la última registrada (%).', v_veh.lectura_actual; end if;
  insert into cuadrilla_revisiones (id_local, recorrido_id, vehiculo_id, fecha_hora, lugar, lectura, combustible, checklist, llantas, danos, resultado, observacion)
  values (nullif(p->>'id_local', '')::uuid, nullif(p->>'recorrido_id', '')::uuid, v_veh.id, coalesce(nullif(p->>'fecha_hora', '')::timestamptz, now()), nullif(trim(p->>'lugar'), ''),
          v_lect, nullif(p->>'combustible', ''), coalesce(p->'checklist', '[]'), coalesce(p->'llantas', '[]'), coalesce(p->'danos', '[]'), p->>'resultado', nullif(trim(p->>'observacion'), ''))
  returning * into r;
  if v_lect is not null and v_lect > v_veh.lectura_actual then update vehiculos set lectura_actual = v_lect, lectura_actual_fecha = r.fecha_hora where id = v_veh.id; end if;
  if r.resultado in ('lista','observaciones') then
    if v_veh.estado = 'activo' and v_veh.conductor_asignado_id is null then update vehiculos set estado = 'disponible' where id = v_veh.id; end if;
  else
    if exists (select 1 from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado) then
      select id into v_par from parados where vehiculo_id = v_veh.id and estado = 'parado' and not anulado;
      insert into parados_seguimiento (parado_id, texto, automatico) values (v_par, 'Revisión de cuadrilla: ' || r.observacion, true);
    else
      v_par := guardar_parado(jsonb_build_object('vehiculo_id', v_veh.id, 'tipo_id', coalesce(nullif(p->'parado'->>'tipo_id', ''), (select id::text from parados_tipos where nombre = 'MISCELÁNEA')),
               'categoria', p->'parado'->>'categoria', 'observacion', r.observacion, 'repuestos_faltantes', p->'parado'->>'repuestos_faltantes',
               'fecha_parada', (r.fecha_hora at time zone 'America/Guayaquil')::date, 'turno', case when extract(hour from r.fecha_hora at time zone 'America/Guayaquil') between 6 and 19 then 'dia' else 'noche' end,
               'origen', 'cuadrilla'));
    end if;
    update cuadrilla_revisiones set parado_id = v_par where id = r.id;
  end if;
  return jsonb_build_object('id', r.id, 'resultado', r.resultado, 'parado_id', v_par);
end $$;

create or replace view v_cuadrilla_revisiones as
select r.id, r.recorrido_id, rc.fecha as recorrido_fecha, rc.lugar as recorrido_lugar, r.vehiculo_id, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca,
       ve.estado as estado_vehiculo, ve.conductor_asignado_id is not null as asignada, r.fecha_hora, r.lugar, r.lectura, r.combustible, r.resultado, r.observacion, r.parado_id,
       jsonb_array_length(r.danos) as danos, (select count(*) from jsonb_array_elements(r.checklist) c where c->>'resultado' in ('falta','danado')) as accesorios_novedad,
       u.nombre_completo as revisado_por, r.anulado, r.creado_en
  from cuadrilla_revisiones r join vehiculos ve on ve.id = r.vehiculo_id left join cuadrilla_recorridos rc on rc.id = r.recorrido_id left join usuarios u on u.id = r.creado_por
 where (select puede_parados());
grant select on v_cuadrilla_revisiones to authenticated;

-- ------------------------------------------------- 5. Tablero de atención del día y llamados a taller
alter table ordenes_trabajo add column if not exists locacion text;
alter table ordenes_trabajo add column if not exists programa text;
alter table ordenes_trabajo drop constraint if exists ordenes_trabajo_programa_check;
alter table ordenes_trabajo add constraint ordenes_trabajo_programa_check check (programa is null or programa in ('programado','fuera_programa','unidad_parada'));
alter table ordenes_trabajo add column if not exists prioridad_flota text;
alter table ordenes_trabajo add column if not exists observacion_tablero text;
comment on column ordenes_trabajo.locacion is 'Dónde se atiende la unidad (lista locacion_taller): Distrilógico, soldadura, lavadora, taller externo…';
comment on column ordenes_trabajo.programa is 'programado | fuera_programa | unidad_parada. Vacío = se deduce (preventivo = programado; unidad en parados = unidad parada).';
comment on column ordenes_trabajo.prioridad_flota is 'Prioridad de flota propia (lista prioridad_flota).';

create table if not exists llamados_taller (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  vehiculo_id      uuid not null references vehiculos(id),
  descripcion      text,
  llamados         integer not null default 1 check (llamados > 0),
  ultimo_llamado   timestamptz not null default now(),
  estado           text not null default 'pendiente' check (estado in ('pendiente','llego','cancelado')),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  observacion      text,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
comment on table llamados_taller is 'Unidades llamadas a taller que todavía no llegan (1er llamado, 2do llamado…). Cuando llega y se abre la OT, el llamado se cierra solo.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table llamados_taller enable row level security;
drop policy if exists leer on llamados_taller;
create policy leer on llamados_taller for select to authenticated using ((select rol_actual()) is not null);
grant select on llamados_taller to authenticated;
revoke insert, update, delete on llamados_taller from authenticated;

create or replace function registrar_llamado(p_vehiculo uuid, p_descripcion text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare l llamados_taller;
begin
  if not es_jefe() then raise exception 'Los llamados los registra el supervisor.'; end if;
  select * into l from llamados_taller where vehiculo_id = p_vehiculo and estado = 'pendiente' order by creado_en desc limit 1;
  if l.id is not null then
    update llamados_taller set llamados = llamados + 1, ultimo_llamado = now(), descripcion = coalesce(nullif(trim(p_descripcion), ''), descripcion) where id = l.id returning * into l;
  else
    insert into llamados_taller (vehiculo_id, descripcion) values (p_vehiculo, nullif(trim(p_descripcion), '')) returning * into l;
  end if;
  return jsonb_build_object('id', l.id, 'llamados', l.llamados);
end $$;
create or replace function cerrar_llamado(p_id uuid, p_estado text, p_observacion text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_jefe() then raise exception 'Sin permiso.'; end if;
  if p_estado not in ('llego','cancelado') then raise exception 'Estado no válido.'; end if;
  update llamados_taller set estado = p_estado, observacion = nullif(trim(p_observacion), '') where id = p_id and estado = 'pendiente';
end $$;
-- Al abrir la OT de una unidad llamada, el llamado se cierra.
create or replace function tg_ot_cierra_llamado() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update llamados_taller set estado = 'llego', orden_trabajo_id = new.id where vehiculo_id = new.vehiculo_id and estado = 'pendiente';
  return null;
end $$;
drop trigger if exists t7_cierra_llamado on ordenes_trabajo;
create trigger t7_cierra_llamado after insert on ordenes_trabajo for each row when (new.vehiculo_id is not null) execute function tg_ot_cierra_llamado();

create or replace function datos_tablero_ot(p_ot uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_jefe() then raise exception 'El tablero lo actualiza el supervisor.'; end if;
  update ordenes_trabajo set locacion = case when p ? 'locacion' then nullif(p->>'locacion', '') else locacion end,
         programa = case when p ? 'programa' then nullif(p->>'programa', '') else programa end,
         prioridad_flota = case when p ? 'prioridad_flota' then nullif(p->>'prioridad_flota', '') else prioridad_flota end,
         observacion_tablero = case when p ? 'observacion_tablero' then nullif(trim(p->>'observacion_tablero'), '') else observacion_tablero end
   where id = p_ot;
end $$;

-- Atención del día: OT abiertas ese día o antes y todavía abiertas, o entregadas ese día. Turno: día 06:00–19:59, noche el resto.
create or replace function tablero_dia(p_fecha date default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare f date := coalesce(p_fecha, (now() at time zone 'America/Guayaquil')::date); r jsonb;
begin
  if rol_actual() is null then raise exception 'Sin permiso.'; end if;
  with o as (
    select o.*, ve.codigo, ve.placa, trim(coalesce(ve.marca, '') || ' ' || coalesce(ve.modelo, '')) as marca,
           (o.fecha_apertura at time zone 'America/Guayaquil') as apertura_local,
           exists (select 1 from parados p where p.vehiculo_id = o.vehiculo_id and p.estado = 'parado' and not p.anulado) as parada
      from ordenes_trabajo o left join vehiculos ve on ve.id = o.vehiculo_id
     where not o.anulado and (o.fecha_apertura at time zone 'America/Guayaquil')::date <= f
       and (o.estado <> 'entregado' or (o.fecha_cierre at time zone 'America/Guayaquil')::date = f))
  select jsonb_build_object(
    'fecha', f,
    'filas', coalesce((select jsonb_agg(x order by x.orden_turno, x.ingreso) from (
      select o.id, o.numero, o.codigo, o.placa, o.marca, o.apertura_local as ingreso,
             case when extract(hour from o.apertura_local) between 6 and 19 then 'dia' else 'noche' end as turno,
             case when extract(hour from o.apertura_local) between 6 and 19 then 1 else 2 end as orden_turno,
             (o.apertura_local)::date < f as de_dias_anteriores,
             coalesce(o.programa, case when o.parada then 'unidad_parada' when o.motivo_ingreso = 'preventivo' then 'programado' else 'fuera_programa' end) as programa,
             coalesce(o.locacion, case when exists (select 1 from ot_terceros t where t.orden_trabajo_id = o.id and t.estado = 'en_taller' and not t.anulado) then 'TALLER EXTERNO'
                                       when exists (select 1 from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'soldadura')
                                        and not exists (select 1 from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.taller = 'mecanica') then 'SOLDADURA' else 'DISTRILÓGICO' end) as locacion,
             coalesce(nullif((select string_agg(distinct coalesce(t.intervencion_nombre, ''), ', ') from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'no_realizado'), ''),
                      (select string_agg(s.descripcion, ', ') from ot_solicitudes s where s.orden_trabajo_id = o.id and not s.anulado), o.falla_reportada, '') as descripcion,
             (select string_agg(distinct tc.nombres, ', ') from ot_trabajos t join ot_trabajo_tecnicos tt on tt.trabajo_id = t.id and not tt.anulado join tecnicos tc on tc.id = tt.tecnico_id
               where t.orden_trabajo_id = o.id and not t.anulado) as tecnicos,
             case when o.estado = 'entregado' then 'OPERATIVO' when o.parada then 'PARADO' when coalesce(o.locacion, '') = 'UND EN VIAJE' then 'EN VIAJE' else 'EN ATENCIÓN' end as estado_taller,
             o.estado, case when o.estado = 'entregado' then (o.fecha_cierre at time zone 'America/Guayaquil') end as salida, o.fecha_compromiso as compromiso,
             o.observacion_tablero, o.prioridad_flota, o.inmovilizado,
             (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado = 'terminado') as terminados,
             (select count(*) from ot_trabajos t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'no_realizado') as trabajos
        from o) x), '[]'),
    'llamados', coalesce((select jsonb_agg(x order by x.creado_en) from (select l.id, l.fecha, ve.codigo, l.descripcion, l.llamados, l.ultimo_llamado, l.creado_en
        from llamados_taller l join vehiculos ve on ve.id = l.vehiculo_id where l.estado = 'pendiente') x), '[]'),
    'parados', coalesce((select jsonb_agg(x order by x.tipo_dano, x.fecha_parada) from (select id, codigo, marca, tipo_dano, categoria, fecha_parada, dias_parado, atraso, responsable,
        observacion, repuestos_faltantes, compras_pendientes, pronostico_actual from v_parados where estado = 'parado' and not anulado) x), '[]'),
    'atendidas_hoy', (select count(*) from o where o.estado = 'entregado'),
    'ingresos_hoy', (select count(*) from o where o.apertura_local::date = f),
    'en_atencion', (select count(*) from o where o.estado <> 'entregado'),
    'parados_total', (select count(*) from parados where estado = 'parado' and not anulado),
    'disponibles', (select count(*) from vehiculos where estado = 'disponible'),
    'llamados_pendientes', (select count(*) from llamados_taller where estado = 'pendiente'))
  into r;
  return r;
end $$;

-- ------------------------------------------------- 6. Cartera por pagar
alter table proveedores add column if not exists tipo_contribuyente text not null default 'sociedad';
alter table proveedores drop constraint if exists proveedores_tipo_contribuyente_check;
alter table proveedores add constraint proveedores_tipo_contribuyente_check check (tipo_contribuyente in
  ('sociedad','contribuyente_especial','persona_natural_obligada','persona_natural_no_obligada','rimpe_emprendedor','rimpe_negocio_popular'));
alter table proveedores add column if not exists concepto_retencion text not null default 'bienes';
alter table proveedores drop constraint if exists proveedores_concepto_retencion_check;
alter table proveedores add constraint proveedores_concepto_retencion_check check (concepto_retencion in ('bienes','servicios'));
alter table proveedores add column if not exists dias_credito integer not null default 30 check (dias_credito >= 0);
alter table proveedores add column if not exists criticidad text not null default 'B';
alter table proveedores drop constraint if exists proveedores_criticidad_check;
alter table proveedores add constraint proveedores_criticidad_check check (criticidad in ('A','B','C'));
comment on column proveedores.tipo_contribuyente is 'Tipo de negocio para calcular la retención: sociedad, contribuyente especial, persona natural (obligada o no a llevar contabilidad), RIMPE emprendedor o negocio popular.';
comment on column proveedores.concepto_retencion is 'Lo que normalmente factura: bienes o servicios (define el % de retención).';
comment on column proveedores.dias_credito is 'Días de crédito: la factura vence a la fecha de emisión + estos días.';
comment on column proveedores.criticidad is 'A = crítico (pagar primero), B = normal, C = puede esperar. Se copia a sus facturas.';

create table if not exists retenciones_config (
  id                  uuid primary key default gen_random_uuid(),
  tipo_contribuyente  text not null,
  concepto            text not null check (concepto in ('bienes','servicios')),
  renta_pct           numeric(5,2) not null default 0,
  iva_pct             numeric(5,2) not null default 0,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  unique (tipo_contribuyente, concepto)
);
comment on table retenciones_config is 'Porcentajes de retención en la fuente (renta, sobre la base) y de IVA (sobre el IVA) por tipo de proveedor y concepto. VALIDAR CON CONTABILIDAD.';
insert into retenciones_config (tipo_contribuyente, concepto, renta_pct, iva_pct) values
 ('sociedad','bienes',1.75,10), ('sociedad','servicios',2.75,20),
 ('contribuyente_especial','bienes',1.75,0), ('contribuyente_especial','servicios',2.75,0),
 ('persona_natural_obligada','bienes',1.75,30), ('persona_natural_obligada','servicios',2.75,70),
 ('persona_natural_no_obligada','bienes',1.75,30), ('persona_natural_no_obligada','servicios',2.75,70),
 ('rimpe_emprendedor','bienes',1,30), ('rimpe_emprendedor','servicios',1,70),
 ('rimpe_negocio_popular','bienes',0,0), ('rimpe_negocio_popular','servicios',0,0)
on conflict (tipo_contribuyente, concepto) do nothing;

create table if not exists cartera_planes (
  id               uuid primary key default gen_random_uuid(),
  numero           text unique,
  semana_desde     date not null,
  semana_hasta     date not null,
  estado           text not null default 'borrador' check (estado in ('borrador','aprobado')),
  total            numeric(12,2) not null default 0,
  aprobado_por     uuid references usuarios(id),
  aprobado_en      timestamptz,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create table if not exists cartera_documentos (
  id                uuid primary key default gen_random_uuid(),
  proveedor_id      uuid not null references proveedores(id),
  origen            text not null check (origen in ('compra','tercero','manual')),
  origen_id         uuid,
  referencia        text,
  numero_factura    text not null,
  clave_acceso      text,
  fecha_emision     date not null,
  subtotal          numeric(12,2) not null,
  iva               numeric(12,2) not null default 0,
  total             numeric(12,2) not null,
  concepto          text not null default 'bienes' check (concepto in ('bienes','servicios')),
  ret_renta_pct     numeric(5,2) not null default 0,
  ret_iva_pct       numeric(5,2) not null default 0,
  ret_renta         numeric(12,2) not null default 0,
  ret_iva           numeric(12,2) not null default 0,
  valor_pagar       numeric(12,2) not null,
  dias_credito      integer not null default 30,
  vencimiento       date not null,
  criticidad        text not null default 'B' check (criticidad in ('A','B','C')),
  estado            text not null default 'pendiente' check (estado in ('pendiente','programada','pagada')),
  fecha_programada  date,
  plan_id           uuid references cartera_planes(id),
  pago_fecha        date,
  pago_referencia   text,
  observacion       text,
  anulado           boolean not null default false,
  anulado_motivo    text,
  anulado_por       uuid references usuarios(id),
  anulado_en        timestamptz,
  creado_en         timestamptz not null default now(),
  creado_por        uuid references usuarios(id),
  actualizado_en    timestamptz,
  actualizado_por   uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists cartera_origen on cartera_documentos (origen, origen_id) where origen_id is not null and not anulado;
create index if not exists cartera_venc on cartera_documentos (vencimiento) where not anulado and estado <> 'pagada';
comment on table cartera_documentos is 'Cartera por pagar del taller: facturas de proveedores (de compras y terceros de OT, o manuales con XML), con retención, vencimiento, criticidad y plan de pagos. El pago lo hace otro departamento: aquí se planifica y se registra.';
comment on column cartera_documentos.valor_pagar is 'Total − retención de renta − retención de IVA.';
comment on column cartera_documentos.estado is 'pendiente → programada (en un plan de pagos) → pagada (registrado por el maestro o gerente).';
comment on table cartera_planes is 'Plan de pagos semanal: facturas programadas para pagar en la semana; lo aprueba el maestro o el gerente.';

do $$ begin perform aplicar_reglas_comunes(); end $$;
do $$
declare t text;
begin
  foreach t in array array['retenciones_config','cartera_planes','cartera_documentos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select tiene_permiso(''cartera'')))', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on retenciones_config;
create policy escribir on retenciones_config for update to authenticated using ((select es_maestro()));
grant update on retenciones_config to authenticated;

-- Lee subtotal, IVA, total y clave del XML del SRI (o del comprobante autorizado). Devuelve null si no se puede.
create or replace function _xml_factura(p text) returns jsonb
language plpgsql immutable as $$
declare x xml; t text := p; c text;
begin
  if coalesce(trim(p), '') = '' then return null; end if;
  begin
    x := xmlparse(document t);
    if (xpath('//infoTributaria', x))[1] is null then
      c := (xpath('//comprobante/text()', x))[1]::text;
      if c is not null then
        c := replace(replace(replace(replace(c, '&lt;', '<'), '&gt;', '>'), '&quot;', '"'), '&amp;', '&');
        x := xmlparse(document c);
      end if;
    end if;
    return jsonb_build_object('subtotal', ((xpath('//infoFactura/totalSinImpuestos/text()', x))[1])::text::numeric,
                              'total', ((xpath('//infoFactura/importeTotal/text()', x))[1])::text::numeric,
                              'clave', ((xpath('//infoTributaria/claveAcceso/text()', x))[1])::text);
  exception when others then return null;
  end;
end $$;

create or replace function _nuevo_documento_cartera(p_prov uuid, p_origen text, p_origen_id uuid, p_ref text, p_num text, p_fecha date, p_total numeric, p_xml text, p_concepto text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v proveedores; d jsonb := _xml_factura(p_xml); v_sub numeric; v_iva numeric; v_cfg retenciones_config; v_conc text; v_rr numeric; v_ri numeric; v_iva_pct numeric := parametro_num('venta_iva_pct', 15);
begin
  select * into v from proveedores where id = p_prov;
  if v.id is null or p_total is null then return; end if;
  v_sub := coalesce((d->>'subtotal')::numeric, round(p_total / (1 + v_iva_pct / 100), 2));
  v_iva := round(coalesce((d->>'total')::numeric, p_total) - v_sub, 2);
  v_conc := coalesce(p_concepto, v.concepto_retencion);
  select * into v_cfg from retenciones_config where tipo_contribuyente = v.tipo_contribuyente and concepto = v_conc;
  v_rr := round(v_sub * coalesce(v_cfg.renta_pct, 0) / 100, 2);
  v_ri := case when coalesce(parametro_texto('agente_retencion_iva', 'si'), 'si') = 'si' then round(v_iva * coalesce(v_cfg.iva_pct, 0) / 100, 2) else 0 end;
  insert into cartera_documentos (proveedor_id, origen, origen_id, referencia, numero_factura, clave_acceso, fecha_emision, subtotal, iva, total, concepto,
                                  ret_renta_pct, ret_iva_pct, ret_renta, ret_iva, valor_pagar, dias_credito, vencimiento, criticidad)
  values (v.id, p_origen, p_origen_id, p_ref, p_num, d->>'clave', p_fecha, v_sub, v_iva, v_sub + v_iva, v_conc,
          coalesce(v_cfg.renta_pct, 0), case when v_ri > 0 then coalesce(v_cfg.iva_pct, 0) else 0 end, v_rr, v_ri, v_sub + v_iva - v_rr - v_ri,
          v.dias_credito, p_fecha + v.dias_credito, v.criticidad)
  on conflict do nothing;
end $$;

-- Trae a la cartera las facturas registradas en compras y en terceros de OT que todavía no están.
create or replace function sincronizar_cartera() returns integer
language plpgsql security definer set search_path = public as $$
declare n int; r record;
begin
  if not tiene_permiso('cartera') then raise exception 'La cartera es para el maestro y el gerente.'; end if;
  select count(*) into n from cartera_documentos;
  for r in select s.id, s.numero, s.tipo, s.factura_numero, s.factura_fecha, s.factura_valor, s.factura_xml, co.proveedor_id
             from compras_solicitudes s join compras_cotizaciones co on co.id = s.cotizacion_id
            where s.factura_numero is not null and s.factura_valor is not null and not s.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'compra' and c.origen_id = s.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'compra', r.id, r.numero, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml,
                                     case when r.tipo in ('servicio','reparacion') then 'servicios' end);
  end loop;
  for r in select t.id, o.numero || ' · línea ' || t.numero_linea as ref, t.factura_numero, t.factura_fecha, t.factura_valor, t.factura_xml, t.proveedor_id
             from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id
            where t.factura_numero is not null and t.factura_valor is not null and t.proveedor_id is not null and not t.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'tercero' and c.origen_id = t.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'tercero', r.id, r.ref, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml, 'servicios');
  end loop;
  return (select count(*) from cartera_documentos) - n;
end $$;

-- Factura manual (con o sin XML). p: { proveedor_id, numero, fecha, total, xml?, concepto?, referencia?, observacion? }
create or replace function registrar_documento_cartera(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if nullif(p->>'proveedor_id', '') is null or coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'total'), 0) <= 0 then raise exception 'Elija el proveedor y escriba el número y el total de la factura.'; end if;
  if exists (select 1 from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado) then raise exception 'Esa factura ya está en la cartera.'; end if;
  perform _nuevo_documento_cartera((p->>'proveedor_id')::uuid, 'manual', gen_random_uuid(), nullif(trim(p->>'referencia'), ''), trim(p->>'numero'),
          coalesce(nullif(p->>'fecha', '')::date, current_date), _num(p->>'total'), p->>'xml', nullif(p->>'concepto', ''));
  select id into v_id from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado;
  update cartera_documentos set observacion = nullif(trim(p->>'observacion'), '') where id = v_id;
  return v_id;
end $$;

-- Ajustes: criticidad, vencimiento, concepto (recalcula retención), observación.
create or replace function editar_documento_cartera(p_id uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos; v proveedores; v_cfg retenciones_config; v_conc text;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  select * into d from cartera_documentos where id = p_id and not anulado for update;
  if d.id is null then raise exception 'Documento no encontrado.'; end if;
  if d.estado = 'pagada' then raise exception 'Ya está pagada.'; end if;
  select * into v from proveedores where id = d.proveedor_id;
  v_conc := coalesce(nullif(p->>'concepto', ''), d.concepto);
  select * into v_cfg from retenciones_config where tipo_contribuyente = v.tipo_contribuyente and concepto = v_conc;
  update cartera_documentos set criticidad = coalesce(nullif(p->>'criticidad', ''), criticidad), vencimiento = coalesce(nullif(p->>'vencimiento', '')::date, vencimiento),
         concepto = v_conc, observacion = case when p ? 'observacion' then nullif(trim(p->>'observacion'), '') else observacion end,
         ret_renta_pct = coalesce(_num(p->>'ret_renta_pct'), case when v_conc <> d.concepto then v_cfg.renta_pct end, ret_renta_pct),
         ret_iva_pct = coalesce(_num(p->>'ret_iva_pct'), case when v_conc <> d.concepto then v_cfg.iva_pct end, ret_iva_pct)
   where id = p_id;
  update cartera_documentos set ret_renta = round(subtotal * ret_renta_pct / 100, 2), ret_iva = round(iva * ret_iva_pct / 100, 2),
         valor_pagar = total - round(subtotal * ret_renta_pct / 100, 2) - round(iva * ret_iva_pct / 100, 2) where id = p_id;
end $$;

-- Programa facturas para una fecha de pago (crea o usa el plan de esa semana).
create or replace function programar_pagos(p_ids uuid[], p_fecha date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_desde date := p_fecha - (extract(isodow from p_fecha)::int - 1); pl cartera_planes; n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if p_fecha is null then raise exception 'Elija la fecha de pago.'; end if;
  select * into pl from cartera_planes where semana_desde = v_desde and not anulado;
  if pl.id is null then
    insert into cartera_planes (numero, semana_desde, semana_hasta) values (siguiente_numero('PP'), v_desde, v_desde + 6) returning * into pl;
  elsif pl.estado = 'aprobado' then
    update cartera_planes set estado = 'borrador', aprobado_por = null, aprobado_en = null where id = pl.id;
  end if;
  update cartera_documentos set estado = 'programada', fecha_programada = p_fecha, plan_id = pl.id where id = any(p_ids) and not anulado and estado <> 'pagada';
  get diagnostics n = row_count;
  update cartera_planes set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado) where id = pl.id;
  return jsonb_build_object('plan', pl.numero, 'documentos', n);
end $$;
create or replace function desprogramar_pago(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  update cartera_documentos set estado = 'pendiente', fecha_programada = null, plan_id = null where id = p_id and estado = 'programada' returning * into d;
  if d.plan_id is not null or d.id is null then null; end if;
  update cartera_planes pl set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado)
   where pl.id in (select plan_id from cartera_documentos where id = p_id) or pl.total > 0;
end $$;
create or replace function aprobar_plan_pagos(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'El plan de pagos lo aprueba el maestro o el gerente.'; end if;
  update cartera_planes set estado = 'aprobado', aprobado_por = usuario_actual(), aprobado_en = now() where id = p_id and estado = 'borrador' and not anulado;
  if not found then raise exception 'El plan no está en borrador.'; end if;
end $$;
-- El pago lo hace otro departamento: aquí se registra con su referencia.
create or replace function registrar_pago_cartera(p_ids uuid[], p_fecha date, p_referencia text) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(trim(p_referencia), '') = '' then raise exception 'Escriba la referencia del pago (transferencia, cheque…).'; end if;
  update cartera_documentos set estado = 'pagada', pago_fecha = coalesce(p_fecha, current_date), pago_referencia = trim(p_referencia)
   where id = any(p_ids) and not anulado and estado <> 'pagada';
  get diagnostics n = row_count;
  return n;
end $$;
create or replace function anular_documento_cartera(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_gerencia() then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update cartera_documentos set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado <> 'pagada' and not anulado;
  if not found then raise exception 'No se puede anular (pagada o no existe).'; end if;
end $$;

create or replace view v_cartera as
select d.id, d.proveedor_id, p.nombre as proveedor, p.ruc, p.tipo_contribuyente, d.origen, d.referencia, d.numero_factura, d.clave_acceso, d.fecha_emision,
       d.subtotal, d.iva, d.total, d.concepto, d.ret_renta_pct, d.ret_iva_pct, d.ret_renta, d.ret_iva, d.valor_pagar, d.dias_credito, d.vencimiento, d.criticidad,
       d.estado, d.fecha_programada, d.plan_id, pl.numero as plan_numero, pl.estado as plan_estado, d.pago_fecha, d.pago_referencia, d.observacion,
       d.vencimiento - (now() at time zone 'America/Guayaquil')::date as dias_para_vencer,
       case when d.estado = 'pagada' then 'pagada' when d.vencimiento < (now() at time zone 'America/Guayaquil')::date then 'vencida'
            when d.vencimiento <= (now() at time zone 'America/Guayaquil')::date + 7 then 'por_vencer' else 'al_dia' end as situacion,
       d.anulado, d.creado_en
  from cartera_documentos d join proveedores p on p.id = d.proveedor_id left join cartera_planes pl on pl.id = d.plan_id
 where (select tiene_permiso('cartera'));
grant select on v_cartera to authenticated;

create or replace function tablero_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  with d as (select * from cartera_documentos where not anulado), hoy as (select (now() at time zone 'America/Guayaquil')::date h)
  select case when tiene_permiso('cartera') then jsonb_build_object(
    'por_pagar', (select coalesce(sum(valor_pagar), 0) from d where estado <> 'pagada'),
    'documentos', (select count(*) from d where estado <> 'pagada'),
    'vencido', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento < h),
    'por_vencer_7', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento between h and h + 7),
    'programado', (select coalesce(sum(valor_pagar), 0) from d where estado = 'programada'),
    'pagado_mes', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado = 'pagada' and date_trunc('month', pago_fecha) = date_trunc('month', h)),
    'retenciones_pendientes', (select coalesce(sum(ret_renta + ret_iva), 0) from d where estado <> 'pagada'),
    'dias_promedio_pago', (select round(avg(pago_fecha - fecha_emision), 1) from d where estado = 'pagada' and pago_fecha >= current_date - 180),
    'por_facturar', (select coalesce((pendiente_por_facturar(date_trunc('month', current_date)::date, current_date)->>'pendiente')::numeric, 0)),
    'antiguedad', (select jsonb_build_object(
        'al_dia', coalesce(sum(valor_pagar) filter (where vencimiento >= h), 0),
        '1_30', coalesce(sum(valor_pagar) filter (where h - vencimiento between 1 and 30), 0),
        '31_60', coalesce(sum(valor_pagar) filter (where h - vencimiento between 31 and 60), 0),
        '61_90', coalesce(sum(valor_pagar) filter (where h - vencimiento between 61 and 90), 0),
        'mas_90', coalesce(sum(valor_pagar) filter (where h - vencimiento > 90), 0)) from d, hoy where estado <> 'pagada'),
    'por_criticidad', (select coalesce(jsonb_object_agg(criticidad, v), '{}') from (select criticidad, sum(valor_pagar) v from d where estado <> 'pagada' group by 1) x),
    'por_proveedor', (select coalesce(jsonb_agg(x order by x.saldo desc), '[]') from (select p.nombre as proveedor, count(*) n, sum(d.valor_pagar) saldo,
        sum(d.valor_pagar) filter (where d.vencimiento < (select h from hoy)) vencido from d join proveedores p on p.id = d.proveedor_id where d.estado <> 'pagada' group by p.nombre) x)) end
$$;

-- El proveedor ve en su portal el estado de pago de sus facturas.
create or replace function portal_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('numero', numero_factura, 'fecha', fecha_emision, 'total', total, 'retencion', ret_renta + ret_iva, 'a_pagar', valor_pagar,
           'vencimiento', vencimiento, 'estado', estado, 'fecha_programada', fecha_programada, 'pago_fecha', pago_fecha) order by fecha_emision desc), '[]')
    from cartera_documentos where proveedor_id = proveedor_actual() and proveedor_actual() is not null and not anulado
$$;

grant execute on function asignar_lineas_venta(), costo_hora_venta(text), guardar_cotizacion_venta(jsonb), enviar_cotizacion_venta(uuid), aprobar_descuento_venta(uuid, boolean, text),
      responder_cotizacion_venta(uuid, boolean, text), registrar_factura_venta(uuid, text, date, uuid), anular_cotizacion_venta(uuid, text), tablero_ventas(date, date), ve_ventas(),
      guardar_parado(jsonb), seguimiento_parado(uuid, text), liberar_parado(uuid, text, date), anular_parado(uuid, text), ficha_vehiculo(uuid), puede_parados(),
      crear_recorrido(jsonb), cerrar_recorrido(uuid), registrar_revision_cuadrilla(jsonb), registrar_llamado(uuid, text), cerrar_llamado(uuid, text, text), datos_tablero_ot(uuid, jsonb), tablero_dia(date),
      sincronizar_cartera(), registrar_documento_cartera(jsonb), editar_documento_cartera(uuid, jsonb), programar_pagos(uuid[], date), desprogramar_pago(uuid), aprobar_plan_pagos(uuid),
      registrar_pago_cartera(uuid[], date, text), anular_documento_cartera(uuid, text), tablero_cartera(), portal_cartera() to authenticated;
revoke execute on function asignar_lineas_venta(), guardar_cotizacion_venta(jsonb), enviar_cotizacion_venta(uuid), aprobar_descuento_venta(uuid, boolean, text),
       responder_cotizacion_venta(uuid, boolean, text), registrar_factura_venta(uuid, text, date, uuid), anular_cotizacion_venta(uuid, text), tablero_ventas(date, date),
       guardar_parado(jsonb), seguimiento_parado(uuid, text), liberar_parado(uuid, text, date), anular_parado(uuid, text), ficha_vehiculo(uuid),
       crear_recorrido(jsonb), cerrar_recorrido(uuid), registrar_revision_cuadrilla(jsonb), registrar_llamado(uuid, text), cerrar_llamado(uuid, text, text), datos_tablero_ot(uuid, jsonb), tablero_dia(date),
       sincronizar_cartera(), registrar_documento_cartera(jsonb), editar_documento_cartera(uuid, jsonb), programar_pagos(uuid[], date), desprogramar_pago(uuid), aprobar_plan_pagos(uuid),
       registrar_pago_cartera(uuid[], date, text), anular_documento_cartera(uuid, text), tablero_cartera(), portal_cartera(),
       _nuevo_documento_cartera(uuid, text, uuid, text, text, date, numeric, text, text) from public, anon;

-- >>>>>>>>>>>>>>>>>>>> 025_fotos.sql
set client_min_messages = warning;
-- =====================================================================
-- 025 · Fotos en todos los módulos (Google Drive o Cloudflare R2)
--   Cualquier usuario interno activo puede registrar fotos (bodega, compras, controlistas, técnicos…);
--   los proveedores no. Las anula quien la subió o un jefe. Se puede ejecutar más de una vez.
-- =====================================================================
drop policy if exists crear on archivos;
create policy crear on archivos for insert to authenticated with check ((select rol_actual()) is not null);
drop policy if exists modificar on archivos;
create policy modificar on archivos for update to authenticated using (creado_por = (select usuario_actual()) or (select es_jefe()));
comment on table archivos is 'Índice de firmas y fotos. La imagen vive en Google Drive (carpeta "Fotos Taller Distrilogico") o en Cloudflare R2; aquí queda la ruta, el registro al que pertenece y quién la subió.';
comment on column archivos.ruta is 'módulo/año/mes/documento/categoría/archivo.jpg (ej. ot/2026/11/OT-2026-00001/recepcion/….jpg).';

-- >>>>>>>>>>>>>>>>>>>> 026_fase13.sql
-- =====================================================================
-- 026 · Fase 13
--   1. Ficha técnica de mantenimiento (litros de aceite y filtros) por modelo,
--      con excepción por vehículo.
--   2. Análisis de compras: consumo, tendencia, cobertura, tiempo de entrega,
--      lo ya pedido, clasificación ABC, historial de precios y gasto.
--   3. Aplicar mínimo y máximo sugeridos al kardex.
-- Se puede correr más de una vez.
-- =====================================================================

-- Compras también puede LEER el kardex (para analizar lo que se consume).
create or replace function ve_kardex() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or tiene_permiso('compras') or rol_actual() = 'supervisor' $$;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('compras_meses_analisis', '6', 'numero', 'Análisis de compras: meses de consumo que se promedian (3, 6 o 12).'),
 ('compras_cobertura_dias', '30', 'numero', 'Análisis de compras: días de consumo que debe cubrir cada compra.'),
 ('compras_seguridad_dias', '7', 'numero', 'Análisis de compras: días de stock de seguridad (por si el proveedor se atrasa o sube el consumo).'),
 ('compras_dias_entrega', '7', 'numero', 'Análisis de compras: días de entrega cuando no hay historial del artículo.'),
 ('compras_horizonte_preventivo', '30', 'numero', 'Análisis de compras: días hacia adelante para calcular lo que piden los mantenimientos próximos.')
on conflict (clave) do nothing;

-- ------------------------------------------------- 1. Ficha técnica de mantenimiento
create table if not exists componentes_ficha (
  id               uuid primary key default gen_random_uuid(),
  nombre           text not null,
  tipo             text not null default 'filtro' check (tipo in ('liquido','filtro','otro')),
  unidad           text not null default 'UND',
  sistema          text check (sistema in ('aceite','caja','embrague','frenos','llantas','radiador','inyeccion','baterias')),
  orden            int not null default 0,
  activo           boolean not null default true,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id)
);
create unique index if not exists componentes_ficha_nombre on componentes_ficha (upper(nombre));
comment on table componentes_ficha is 'Qué se registra en la ficha técnica (aceites, filtros…). sistema = con qué mantenimiento preventivo se cambia.';

insert into componentes_ficha (nombre, tipo, unidad, sistema, orden)
select * from (values
  ('ACEITE DE MOTOR','liquido','L','aceite',1), ('ACEITE DE CAJA','liquido','L','caja',2), ('ACEITE DE DIFERENCIAL','liquido','L','caja',3),
  ('ACEITE HIDRÁULICO','liquido','L',null,4), ('REFRIGERANTE','liquido','L',null,5),
  ('FILTRO DE ACEITE','filtro','UND','aceite',10), ('FILTRO DE COMBUSTIBLE PRIMARIO','filtro','UND','aceite',11), ('FILTRO DE COMBUSTIBLE SECUNDARIO','filtro','UND','aceite',12),
  ('FILTRO DE AIRE PRIMARIO','filtro','UND','aceite',13), ('FILTRO DE AIRE SECUNDARIO','filtro','UND','aceite',14), ('SEPARADOR DE AGUA','filtro','UND','aceite',15),
  ('FILTRO SECANTE','filtro','UND',null,16)) x(n, t, u, s, o)
 where not exists (select 1 from componentes_ficha);

create table if not exists fichas_mantenimiento (
  id               uuid primary key default gen_random_uuid(),
  marca            text not null,
  modelo           text not null,
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists fichas_mant_modelo on fichas_mantenimiento (marca, modelo) where not anulado;
comment on table fichas_mantenimiento is 'Ficha técnica por marca y modelo: la heredan todos los vehículos con esa marca y modelo.';

create table if not exists fichas_mantenimiento_items (
  id               uuid primary key default gen_random_uuid(),
  ficha_id         uuid references fichas_mantenimiento(id),
  vehiculo_id      uuid references vehiculos(id),
  componente_id    uuid not null references componentes_ficha(id),
  cantidad         numeric(10,2) check (cantidad is null or cantidad >= 0),
  especificacion   text,
  articulo_id      uuid references articulos(id),
  cantidad_articulo numeric(10,3) check (cantidad_articulo is null or cantidad_articulo >= 0),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check ((ficha_id is null) <> (vehiculo_id is null)),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create unique index if not exists fichas_items_modelo on fichas_mantenimiento_items (ficha_id, componente_id) where not anulado and ficha_id is not null;
create unique index if not exists fichas_items_vehiculo on fichas_mantenimiento_items (vehiculo_id, componente_id) where not anulado and vehiculo_id is not null;
alter table fichas_mantenimiento_items add column if not exists cantidad_articulo numeric(10,3);
comment on column fichas_mantenimiento_items.cantidad_articulo is 'Cuánto se saca del kardex en la unidad del artículo (ej. 18 L = 4,75 galones). Vacío = igual a cantidad.';
comment on table fichas_mantenimiento_items is 'Líquidos y filtros de una ficha (ficha_id) o la excepción de un vehículo (vehiculo_id). En la excepción, cantidad 0 = ese carro no lleva.';

create or replace function tg_ficha_mant() returns trigger
language plpgsql as $$
begin
  new.marca := upper(trim(new.marca)); new.modelo := upper(trim(new.modelo));
  if new.marca = '' or new.modelo = '' then raise exception 'Falta la marca o el modelo.'; end if;
  return new;
end $$;
drop trigger if exists t3_ficha_mant on fichas_mantenimiento;
create trigger t3_ficha_mant before insert or update on fichas_mantenimiento for each row execute function tg_ficha_mant();

create or replace function tg_componente_ficha() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre)); new.unidad := upper(trim(coalesce(new.unidad, 'UND')));
  if new.nombre = '' then raise exception 'Falta el nombre.'; end if;
  return new;
end $$;
drop trigger if exists t3_componente_ficha on componentes_ficha;
create trigger t3_componente_ficha before insert or update on componentes_ficha for each row execute function tg_componente_ficha();

do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function puede_fichas() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or tiene_permiso('editar_catalogos') $$;
grant execute on function puede_fichas() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['componentes_ficha','fichas_mantenimiento','fichas_mantenimiento_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
drop policy if exists escribir on componentes_ficha;
create policy escribir on componentes_ficha for all to authenticated using ((select es_gerencia())) with check ((select es_gerencia()));
grant insert, update on componentes_ficha to authenticated;

-- Ficha que le toca a cada vehículo: lo propio del vehículo y, si no, lo de su modelo.
create or replace view v_ficha_tecnica as
select v.id as vehiculo_id, v.codigo, v.placa, v.marca, v.modelo, f.id as ficha_id,
       c.id as componente_id, c.nombre as componente, c.tipo, c.unidad, c.sistema, c.orden,
       case when iv.id is not null then 'vehiculo' else 'modelo' end as origen,
       case when iv.id is not null then iv.cantidad else im.cantidad end as cantidad,
       case when iv.id is not null then iv.especificacion else im.especificacion end as especificacion,
       a.id as articulo_id, a.codigo as articulo_codigo, a.nombre as articulo_nombre,
       case when a.id is null then null else coalesce(case when iv.id is not null then iv.cantidad_articulo else im.cantidad_articulo end,
            case when iv.id is not null then iv.cantidad else im.cantidad end) end as cantidad_articulo
  from vehiculos v
  left join fichas_mantenimiento f on not f.anulado and f.marca = upper(trim(v.marca)) and f.modelo = upper(trim(v.modelo))
  cross join componentes_ficha c
  left join fichas_mantenimiento_items im on im.ficha_id = f.id and im.componente_id = c.id and not im.anulado
  left join fichas_mantenimiento_items iv on iv.vehiculo_id = v.id and iv.componente_id = c.id and not iv.anulado
  left join articulos a on a.id = case when iv.id is not null then iv.articulo_id else im.articulo_id end
 where c.activo and (iv.id is not null or im.id is not null)
   and (select rol_actual()) is not null;
grant select on v_ficha_tecnica to authenticated;

-- Modelos de la flota con cuántas unidades tienen y si ya tienen ficha.
create or replace view v_fichas_modelos as
with modelos as (
  select upper(trim(marca)) as marca, upper(trim(modelo)) as modelo, count(*) as unidades,
         string_agg(codigo, ', ' order by codigo) as codigos
    from vehiculos where coalesce(trim(marca), '') <> '' and coalesce(trim(modelo), '') <> '' and estado not in ('baja','inactivo')
   group by 1, 2
)
select coalesce(f.marca, m.marca) as marca, coalesce(f.modelo, m.modelo) as modelo, f.id as ficha_id, f.observacion,
       coalesce(m.unidades, 0) as unidades, m.codigos,
       (select count(*) from fichas_mantenimiento_items i where i.ficha_id = f.id and not i.anulado) as componentes,
       (select count(distinct i.vehiculo_id) from fichas_mantenimiento_items i join vehiculos v on v.id = i.vehiculo_id
         where not i.anulado and upper(trim(v.marca)) = coalesce(f.marca, m.marca) and upper(trim(v.modelo)) = coalesce(f.modelo, m.modelo)) as con_excepcion
  from modelos m
  full join (select * from fichas_mantenimiento where not anulado) f on f.marca = m.marca and f.modelo = m.modelo
 where (select rol_actual()) is not null;
grant select on v_fichas_modelos to authenticated;

create or replace function _componente_ficha(p_texto text) returns uuid
language sql stable security definer set search_path = public as $$
  select id from componentes_ficha where id::text = p_texto or upper(trim(nombre)) = upper(trim(p_texto)) limit 1
$$;

create or replace function _articulo_ficha(p jsonb) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if nullif(p->>'articulo_id', '') is not null then
    select id into v from articulos where id = (p->>'articulo_id')::uuid and not anulado;
    if v is null then raise exception 'El artículo del kardex no existe.'; end if;
    return v;
  end if;
  if nullif(trim(p->>'articulo_codigo'), '') is not null then
    select id into v from articulos where upper(codigo) = upper(trim(p->>'articulo_codigo')) and not anulado;
    if v is null then raise exception 'No hay un artículo del kardex con el código %.', trim(p->>'articulo_codigo'); end if;
  end if;
  return v;
end $$;

-- Guarda una línea de la ficha (o la quita si viene sin cantidad ni especificación).
create or replace function _poner_item_ficha(p_ficha uuid, p_vehiculo uuid, it jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_comp uuid := _componente_ficha(it->>'componente_id'); v_art uuid; v_cant numeric; v_cart numeric; v_esp text; v_id uuid;
begin
  if v_comp is null then v_comp := _componente_ficha(it->>'componente'); end if;
  if v_comp is null then raise exception 'No existe el componente "%".', coalesce(it->>'componente', it->>'componente_id'); end if;
  v_cant := _num(it->>'cantidad'); v_esp := nullif(trim(it->>'especificacion'), ''); v_art := _articulo_ficha(it);
  v_cart := case when v_art is null then null else _num(it->>'cantidad_articulo') end;
  if v_cant < 0 or v_cart < 0 then raise exception 'La cantidad no puede ser negativa.'; end if;
  select id into v_id from fichas_mantenimiento_items
   where not anulado and componente_id = v_comp and ((p_ficha is not null and ficha_id = p_ficha) or (p_vehiculo is not null and vehiculo_id = p_vehiculo));
  if coalesce((it->>'quitar')::boolean, false) or (v_cant is null and v_esp is null and v_art is null) then
    if v_id is not null then update fichas_mantenimiento_items set anulado = true, anulado_motivo = 'Quitado de la ficha' where id = v_id; end if;
    return 0;
  end if;
  if v_id is null then
    insert into fichas_mantenimiento_items (ficha_id, vehiculo_id, componente_id, cantidad, especificacion, articulo_id, cantidad_articulo)
    values (p_ficha, p_vehiculo, v_comp, v_cant, v_esp, v_art, v_cart);
  else
    update fichas_mantenimiento_items set cantidad = v_cant, especificacion = v_esp, articulo_id = v_art, cantidad_articulo = v_cart where id = v_id;
  end if;
  return 1;
end $$;

create or replace function guardar_ficha_mantenimiento(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v fichas_mantenimiento; it jsonb;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  if nullif(p->>'id', '') is not null then
    select * into v from fichas_mantenimiento where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Ficha no encontrada.'; end if;
    update fichas_mantenimiento set observacion = nullif(trim(p->>'observacion'), '') where id = v.id;
  else
    select * into v from fichas_mantenimiento where not anulado and marca = upper(trim(p->>'marca')) and modelo = upper(trim(p->>'modelo'));
    if v.id is null then
      insert into fichas_mantenimiento (marca, modelo, observacion) values (p->>'marca', p->>'modelo', nullif(trim(p->>'observacion'), '')) returning * into v;
    elsif p ? 'observacion' then
      update fichas_mantenimiento set observacion = nullif(trim(p->>'observacion'), '') where id = v.id;
    end if;
  end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    perform _poner_item_ficha(v.id, null, it);
  end loop;
  return v.id;
end $$;

create or replace function guardar_ficha_vehiculo(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare v_veh uuid; it jsonb; n int := 0;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  select id into v_veh from vehiculos where id = nullif(p->>'vehiculo_id', '')::uuid;
  if v_veh is null then raise exception 'Vehículo no encontrado.'; end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    -- usar_modelo = quitar la excepción y volver a lo del modelo
    if coalesce((it->>'usar_modelo')::boolean, false) then it := it || '{"quitar":true}'::jsonb; end if;
    n := n + _poner_item_ficha(null, v_veh, it);
  end loop;
  return n;
end $$;

create or replace function anular_ficha_mantenimiento(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update fichas_mantenimiento_items set anulado = true, anulado_motivo = 'Ficha anulada: ' || trim(p_motivo) where ficha_id = p_id and not anulado;
  update fichas_mantenimiento set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
end $$;

-- Carga desde la plantilla de Excel: una fila por marca + modelo + componente.
-- Las filas con error se saltan y se devuelven en "errores".
create or replace function cargar_fichas_mantenimiento(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f jsonb; i int := 0; v_ficha uuid; n int := 0; fichas uuid[] := '{}'; errores jsonb := '[]'::jsonb;
begin
  if not puede_fichas() then raise exception 'Las fichas técnicas las llenan bodega y los jefes.'; end if;
  for f in select * from jsonb_array_elements(coalesce(p->'filas', '[]'::jsonb)) loop
    i := i + 1;
    begin
      if coalesce(trim(f->>'marca'), '') = '' or coalesce(trim(f->>'modelo'), '') = '' then raise exception 'Falta la marca o el modelo.'; end if;
      if _num(f->>'cantidad') is null and coalesce(trim(f->>'especificacion'), '') = '' and coalesce(trim(f->>'articulo_codigo'), '') = '' then continue; end if;
      v_ficha := guardar_ficha_mantenimiento(jsonb_build_object('marca', f->>'marca', 'modelo', f->>'modelo'));
      n := n + _poner_item_ficha(v_ficha, null, f);
      if not v_ficha = any(fichas) then fichas := fichas || v_ficha; end if;
    exception when others then
      errores := errores || jsonb_build_object('fila', coalesce((f->>'fila')::int, i), 'error', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('fichas', coalesce(array_length(fichas, 1), 0), 'items', n, 'errores', errores);
end $$;

-- ------------------------------------------------- 2. Análisis de compras
create or replace function ve_analisis_compras() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or tiene_permiso('bodega') or es_jefe() $$;
grant execute on function ve_analisis_compras() to authenticated;
create or replace function ve_precios_compra() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('compras') or tiene_permiso('ver_costos') $$;

-- Datos por artículo. El cálculo de cuánto pedir se hace en la pantalla con estos datos
-- (para sumar lo que piden los mantenimientos próximos).
create or replace function analisis_compras(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_hoy date := (now() at time zone 'America/Guayaquil')::date;
  v_meses int := greatest(1, least(12, coalesce(_num(p->>'meses'), parametro_num('compras_meses_analisis', 6))::int));
  v_costos boolean := tiene_permiso('ver_costos'); v_precios boolean := ve_precios_compra();
  v_ent_global numeric; r jsonb;
begin
  if not ve_analisis_compras() then raise exception 'El análisis de compras es para compras, bodega y los jefes.'; end if;

  -- Tiempo de entrega promedio de todas las compras de artículos del último año (respaldo cuando el artículo no tiene historial).
  select round(avg(dias)) into v_ent_global from (
    select (select min(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) - s.fecha as dias
      from compras_solicitudes s
     where not s.anulado and s.fecha > v_hoy - 365
       and exists (select 1 from compras_lineas l where l.solicitud_id = s.id and l.articulo_id is not null and not l.anulado)) x
   where dias is not null and dias >= 0;

  with sal as (
    select articulo_id, fecha, salida from movimientos_inventario
     where not anulado and salida > 0 and ajuste is null and ajuste_mes is null and fecha > v_hoy - 365
  ), cons as (
    select articulo_id,
           sum(salida) filter (where fecha > v_hoy - 91) as c3,
           sum(salida) filter (where fecha > v_hoy - 182) as c6,
           sum(salida) as c12,
           sum(salida) filter (where fecha > v_hoy - 182 and fecha <= v_hoy - 91) as c3_ant,
           sum(salida) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as cv,
           count(distinct date_trunc('month', fecha)) filter (where fecha > v_hoy - (v_meses * 365 / 12)) as meses_con,
           max(fecha) as ultima_salida
      from sal group by articulo_id
  ), ent as (
    select l.articulo_id, round(avg(x.dias)) as dias, count(*) as compras
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado and s.fecha > v_hoy - 365
      cross join lateral (select min(rc.fecha) - s.fecha as dias from compras_recepciones rc
                           join compras_recepcion_items ri on ri.recepcion_id = rc.id and ri.linea_id = l.id
                          where not rc.anulado) x
     where not l.anulado and l.articulo_id is not null and x.dias is not null and x.dias >= 0
     group by l.articulo_id
  ), camino as (
    select l.articulo_id, sum(greatest(l.cantidad - coalesce((select sum(ri.cantidad) from compras_recepcion_items ri
                                 join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id), 0), 0)) as cantidad,
           string_agg(distinct s.numero, ', ') as solicitudes
      from compras_lineas l join compras_solicitudes s on s.id = l.solicitud_id
     where not l.anulado and not s.anulado and l.articulo_id is not null
       and s.estado in ('solicitado','cotizando','por_aprobar','aprobado','ordenado','recibido_parcial')
     group by l.articulo_id
  ), precio as (
    select distinct on (l.articulo_id) l.articulo_id, ci.precio_unitario as precio, pr.nombre as proveedor, c.fecha
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado
      join compras_cotizaciones c on c.id = s.cotizacion_id and not c.anulado
      join compras_cotizacion_items ci on ci.cotizacion_id = c.id and ci.linea_id = l.id
      join proveedores pr on pr.id = c.proveedor_id
     where not l.anulado and l.articulo_id is not null
     order by l.articulo_id, c.fecha desc, c.creado_en desc
  ), base as (
    select a.id, a.codigo, a.nombre, a.tipo, lv.nombre as linea, sa.saldo, a.minimo, a.maximo,
           coalesce(c.c3, 0) as c3, coalesce(c.c6, 0) as c6, coalesce(c.c12, 0) as c12, coalesce(c.c3_ant, 0) as c3_ant,
           round(coalesce(c.cv, 0) / v_meses, 3) as mensual,
           round(coalesce(c.cv, 0) / (v_meses * 365.0 / 12), 4) as diario,
           coalesce(c.meses_con, 0) as meses_con_consumo, c.ultima_salida,
           e.dias as dias_entrega_articulo, e.compras as compras_12m,
           coalesce(ca.cantidad, 0) as en_camino, ca.solicitudes,
           coalesce(ac.costo, 0) as costo_int, pc.precio, pc.proveedor, pc.fecha as precio_fecha
      from articulos a
      join v_saldos_articulo sa on sa.id = a.id
      left join lineas_venta lv on lv.id = a.linea_venta_id
      left join cons c on c.articulo_id = a.id
      left join ent e on e.articulo_id = a.id
      left join camino ca on ca.articulo_id = a.id
      left join precio pc on pc.articulo_id = a.id
      left join articulos_costos ac on ac.articulo_id = a.id
     where not a.anulado and (coalesce(c.c12, 0) > 0 or a.minimo is not null or coalesce(ca.cantidad, 0) > 0)
  ), abc as (
    select b.*, b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) as valor12,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over (order by b.c12 * greatest(b.costo_int, coalesce(b.precio, 0)) desc, b.id) as acumulado,
           sum(b.c12 * greatest(b.costo_int, coalesce(b.precio, 0))) over () as total
      from base b
  )
  select jsonb_build_object(
    'parametros', jsonb_build_object('meses', v_meses, 'cobertura_dias', parametro_num('compras_cobertura_dias', 30), 'seguridad_dias', parametro_num('compras_seguridad_dias', 7),
                                     'dias_entrega', parametro_num('compras_dias_entrega', 7), 'dias_entrega_promedio', v_ent_global,
                                     'horizonte_preventivo', parametro_num('compras_horizonte_preventivo', 30), 'costos', v_costos, 'precios', v_precios),
    'articulos', coalesce(jsonb_agg(jsonb_build_object(
      'id', id, 'codigo', codigo, 'nombre', nombre, 'tipo', tipo, 'linea', linea, 'saldo', saldo, 'minimo', minimo, 'maximo', maximo,
      'c3', c3, 'c6', c6, 'c12', c12, 'c3_ant', c3_ant, 'mensual', mensual, 'diario', diario,
      'tendencia', case when c3_ant > 0 then round((c3 - c3_ant) / c3_ant * 100) when c3 > 0 then 100 end,
      'meses_con_consumo', meses_con_consumo, 'ultima_salida', ultima_salida,
      'dias_entrega', coalesce(dias_entrega_articulo, v_ent_global, parametro_num('compras_dias_entrega', 7)),
      'dias_entrega_fuente', case when dias_entrega_articulo is not null then 'articulo' when v_ent_global is not null then 'promedio' else 'parametro' end,
      'compras_12m', coalesce(compras_12m, 0), 'en_camino', en_camino, 'solicitudes', solicitudes,
      'abc', case when valor12 <= 0 or total <= 0 then null when acumulado - valor12 < total * 0.8 then 'A' when acumulado - valor12 < total * 0.95 then 'B' else 'C' end,
      'costo', case when v_costos and tipo = 'CONTABLE' then costo_int end,
      'valor_12m', case when v_costos or v_precios then round(valor12, 2) end,
      'precio', case when v_precios then precio end, 'proveedor', case when v_precios then proveedor end, 'precio_fecha', case when v_precios then precio_fecha end
    ) order by nombre), '[]'::jsonb))
    into r from abc;
  return r;
end $$;

-- Todos los precios cotizados de un artículo (para ver quién vende más barato y si subió).
create or replace function historial_precios_articulo(p_articulo uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not ve_precios_compra() then raise exception 'Los precios los ven compras y quien tiene "ver costos".'; end if;
  return coalesce((select jsonb_agg(x order by x.fecha desc) from (
    select c.fecha, s.numero as solicitud, s.id as solicitud_id, pr.nombre as proveedor, ci.precio_unitario as precio, l.cantidad, l.unidad,
           (s.cotizacion_id = c.id) as elegida, c.plazo_entrega_dias
      from compras_lineas l
      join compras_solicitudes s on s.id = l.solicitud_id and not s.anulado
      join compras_cotizacion_items ci on ci.linea_id = l.id
      join compras_cotizaciones c on c.id = ci.cotizacion_id and not c.anulado
      join proveedores pr on pr.id = c.proveedor_id
     where l.articulo_id = p_articulo and not l.anulado) x), '[]'::jsonb);
end $$;

-- Gasto en compras aprobadas por mes, proveedor y línea (sin IVA).
create or replace function gasto_compras(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not ve_precios_compra() then raise exception 'El gasto lo ven compras y quien tiene "ver costos".'; end if;
  with l as (
    select to_char(coalesce(s.aprobado_en at time zone 'America/Guayaquil', s.fecha::timestamp), 'YYYY-MM') as mes,
           pr.nombre as proveedor, coalesce(lv.nombre, case when l.articulo_id is null then 'Sin artículo · ' || s.tipo else 'Sin línea' end) as linea,
           round(ci.precio_unitario * l.cantidad, 2) as monto, s.id as solicitud_id,
           (select min(rc.fecha) from compras_recepciones rc where rc.solicitud_id = s.id and not rc.anulado) - s.fecha as dias
      from compras_solicitudes s
      join compras_cotizaciones c on c.id = s.cotizacion_id and not c.anulado
      join proveedores pr on pr.id = c.proveedor_id
      join compras_lineas l on l.solicitud_id = s.id and not l.anulado
      join compras_cotizacion_items ci on ci.cotizacion_id = c.id and ci.linea_id = l.id
      left join articulos a on a.id = l.articulo_id
      left join lineas_venta lv on lv.id = a.linea_venta_id
     where not s.anulado and s.estado in ('aprobado','ordenado','recibido_parcial','recibido','facturado')
       and coalesce((s.aprobado_en at time zone 'America/Guayaquil')::date, s.fecha) between p_desde and p_hasta
  )
  select jsonb_build_object(
    'total', coalesce((select sum(monto) from l), 0),
    'compras', (select count(distinct solicitud_id) from l),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (select mes, sum(monto) as monto, count(distinct solicitud_id) as compras from l group by mes) x), '[]'::jsonb),
    'por_proveedor', coalesce((select jsonb_agg(x order by x.monto desc) from (
        select l1.proveedor, sum(l1.monto) as monto, count(distinct l1.solicitud_id) as compras,
               (select round(avg(q.dias)) from (select distinct l2.solicitud_id, l2.dias from l l2 where l2.proveedor = l1.proveedor and l2.dias >= 0) q) as dias_entrega
          from l l1 group by l1.proveedor) x), '[]'::jsonb),
    'por_linea', coalesce((select jsonb_agg(x order by x.monto desc) from (select linea, sum(monto) as monto, count(distinct solicitud_id) as compras from l group by linea) x), '[]'::jsonb))
  into r;
  return r;
end $$;

-- ------------------------------------------------- 3. Aplicar mínimo y máximo sugeridos
create or replace function aplicar_minmax(p jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare it jsonb; n int := 0; v_min numeric; v_max numeric;
begin
  if not (tiene_permiso('bodega') or es_gerencia()) then raise exception 'El mínimo y el máximo los cambian bodega, el gerente o el maestro.'; end if;
  for it in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    v_min := _num(it->>'minimo'); v_max := _num(it->>'maximo');
    if v_min is null or v_max is null or v_min < 0 or v_max < v_min then raise exception 'Mínimo y máximo no válidos para un artículo (el máximo debe ser mayor o igual al mínimo).'; end if;
    update articulos set minimo = v_min, maximo = v_max where id = (it->>'articulo_id')::uuid and not anulado
      and (minimo is distinct from v_min or maximo is distinct from v_max);
    if found then n := n + 1; end if;
  end loop;
  return n;
end $$;

do $$
declare f text;
begin
  foreach f in array array['guardar_ficha_mantenimiento(jsonb)','guardar_ficha_vehiculo(jsonb)','anular_ficha_mantenimiento(uuid,text)','cargar_fichas_mantenimiento(jsonb)',
                           'analisis_compras(jsonb)','historial_precios_articulo(uuid)','gasto_compras(date,date)','aplicar_minmax(jsonb)','ve_precios_compra()'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_componente_ficha(text)','_articulo_ficha(jsonb)','_poner_item_ficha(uuid,uuid,jsonb)'] loop
    execute format('revoke all on function %s from public', f);
  end loop;
end $$;

-- >>>>>>>>>>>>>>>>>>>> 027_friccion.sql
-- =====================================================================
-- 027 · Taller de fricción
-- Reconstrucción de piezas de frenos y embragues (zapatas, tambores, discos,
-- discos y platos de embrague). Cada pieza que entra es una orden FR:
--   recibida → en proceso → terminada → entregada (a la OT o a bodega) · o no reparable.
-- Los insumos (bandas, remaches, pegamento) salen de la bodega principal (kardex).
-- Lo que se entrega a bodega ENTRA al kardex como pieza reconstruida.
-- El técnico de fricción tiene sueldo fijo (no entra al pago por producción).
-- Se puede correr más de una vez.
-- =====================================================================

-- ------------------------------------------------- Especialidad, numeración y kardex
alter table tecnicos drop constraint if exists tecnicos_especialidad_check;
alter table tecnicos add constraint tecnicos_especialidad_check check (especialidad in ('mecanica','soldadura','ambas','friccion'));

alter table contadores_documento drop constraint if exists contadores_documento_tipo_documento_check;
alter table contadores_documento add constraint contadores_documento_tipo_documento_check check (tipo_documento in ('AR','AE','OT','SC','RC','GC','VC','RP','CV','RV','PP','FR'));

alter table movimientos_inventario drop constraint if exists movimientos_inventario_origen_check;
alter table movimientos_inventario add constraint movimientos_inventario_origen_check check (origen in ('kardex','manual','ot','compra','rescate','caja','transferencia','friccion'));
create or replace function tg_movimiento_compra() returns trigger
language plpgsql as $$
begin
  if importando() or _permitido('compra') or _permitido('rescate') or _permitido('caja') or _permitido('transferencia') or _permitido('friccion') then return new; end if;
  if tg_op = 'INSERT' and new.origen in ('compra','rescate','caja','transferencia','friccion') then raise exception 'Este movimiento se registra desde su módulo (Compras, Rescates, Caja chica, Bodega de soldadura o Taller de fricción).'; end if;
  if tg_op = 'UPDATE' and old.origen in ('compra','rescate','caja','transferencia','friccion') and (new.entrada, new.salida, new.articulo_id, new.fecha, new.anulado, new.origen) is distinct from (old.entrada, old.salida, old.articulo_id, old.fecha, old.anulado, old.origen) then
    raise exception 'Este movimiento viene de %: corríjalo desde ese módulo.', case old.origen when 'compra' then 'una compra' when 'rescate' then 'un rescate' when 'caja' then 'la caja chica' when 'friccion' then 'el taller de fricción' else 'la bodega de soldadura' end;
  end if;
  return new;
end $$;

-- El técnico de fricción tiene sueldo fijo: su esquema de nómina queda "sin bono".
create or replace function tg_tecnico_friccion() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.especialidad = 'friccion' and (tg_op = 'INSERT' or old.especialidad is distinct from 'friccion') then
    insert into tecnicos_nomina (tecnico_id, aplica_bono, observacion) values (new.id, false, 'Taller de fricción: sueldo fijo')
    on conflict (tecnico_id) do update set aplica_bono = false;
  end if;
  return new;
end $$;
drop trigger if exists t5_tecnico_friccion on tecnicos;
create trigger t5_tecnico_friccion after insert or update of especialidad on tecnicos for each row execute function tg_tecnico_friccion();

-- ------------------------------------------------- Catálogo de trabajos de fricción
create table if not exists friccion_trabajos (
  id                     uuid primary key default gen_random_uuid(),
  pieza                  text not null,
  nombre                 text not null,
  horas_estandar         numeric(6,2) check (horas_estandar is null or horas_estandar >= 0),
  precio_nuevo           numeric(12,2) check (precio_nuevo is null or precio_nuevo >= 0),
  articulo_reconstruido_id uuid references articulos(id),
  orden                  int not null default 0,
  activo                 boolean not null default true,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);
create unique index if not exists friccion_trabajos_nombre on friccion_trabajos (upper(pieza), upper(nombre));
comment on table friccion_trabajos is 'Trabajos que hace el taller de fricción (pieza + trabajo).';
comment on column friccion_trabajos.precio_nuevo is 'Precio de referencia de la pieza NUEVA: sirve para calcular cuánto se ahorra reconstruyendo.';
comment on column friccion_trabajos.articulo_reconstruido_id is 'Artículo del kardex donde entra la pieza reconstruida cuando se entrega a bodega.';

insert into friccion_trabajos (pieza, nombre, horas_estandar, orden)
select * from (values
  ('ZAPATA DE FRENO', 'REMACHADO DE BANDA', 1.0, 1), ('ZAPATA DE FRENO', 'PEGADO DE BANDA', 1.0, 2),
  ('TAMBOR DE FRENO', 'RECTIFICADO', 1.5, 3), ('DISCO DE FRENO', 'RECTIFICADO', 1.0, 4),
  ('DISCO DE EMBRAGUE', 'FORRADO / RECONSTRUCCIÓN', 2.0, 5), ('PLATO DE EMBRAGUE (PRENSA)', 'RECONSTRUCCIÓN', 2.5, 6),
  ('VOLANTE', 'RECTIFICADO', 1.5, 7)) x(p, n, h, o)
 where not exists (select 1 from friccion_trabajos);

create or replace function tg_friccion_trabajo() returns trigger
language plpgsql as $$
begin
  new.pieza := upper(trim(new.pieza)); new.nombre := upper(trim(new.nombre));
  if new.pieza = '' or new.nombre = '' then raise exception 'Falta la pieza o el trabajo.'; end if;
  return new;
end $$;
drop trigger if exists t3_friccion_trabajo on friccion_trabajos;
create trigger t3_friccion_trabajo before insert or update on friccion_trabajos for each row execute function tg_friccion_trabajo();

-- ------------------------------------------------- Órdenes de fricción (FR)
create table if not exists friccion_ordenes (
  id                   uuid primary key default gen_random_uuid(),
  numero               text unique,
  fecha_recibido       date not null default ((now() at time zone 'America/Guayaquil')::date),
  trabajo_id           uuid not null references friccion_trabajos(id),
  cantidad             int not null default 1 check (cantidad > 0),
  descripcion          text,
  origen               text not null default 'bodega' check (origen in ('ot','bodega','otro')),
  orden_trabajo_id     uuid references ordenes_trabajo(id),
  vehiculo_id          uuid references vehiculos(id),
  tecnico_id           uuid references tecnicos(id),
  estado               text not null default 'recibido' check (estado in ('recibido','en_proceso','terminado','entregado','no_reparable')),
  iniciado_en          timestamptz,
  terminado_en         timestamptz,
  horas_reales         numeric(6,2) check (horas_reales is null or horas_reales >= 0),
  entregado_en         timestamptz,
  destino              text check (destino in ('ot','bodega')),
  articulo_destino_id  uuid references articulos(id),
  movimiento_entrada_id uuid references movimientos_inventario(id),
  motivo_no_reparable  text,
  observacion          text,
  anulado              boolean not null default false,
  anulado_motivo       text,
  anulado_por          uuid references usuarios(id),
  anulado_en           timestamptz,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id),
  check (origen <> 'ot' or orden_trabajo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists friccion_ordenes_estado on friccion_ordenes (estado) where not anulado;
create index if not exists friccion_ordenes_ot on friccion_ordenes (orden_trabajo_id);
comment on table friccion_ordenes is 'Cada pieza (o lote de piezas iguales) que entra al taller de fricción para reconstruir.';

create table if not exists friccion_insumos (
  id               uuid primary key default gen_random_uuid(),
  orden_id         uuid not null references friccion_ordenes(id),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric not null default 0,
  movimiento_id    uuid references movimientos_inventario(id),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists friccion_insumos_orden on friccion_insumos (orden_id);
comment on table friccion_insumos is 'Insumos (bandas, remaches, pegamento…) que bodega principal despacha a una orden de fricción. Salen del kardex.';

do $$ begin perform aplicar_reglas_comunes(); end $$;

-- ------------------------------------------------- Permisos
create or replace function es_tecnico_friccion() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from tecnicos where id = tecnico_actual() and especialidad = 'friccion')
$$;
create or replace function ve_friccion() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or tiene_permiso('compras') or es_tecnico_friccion() $$;
create or replace function opera_friccion() returns boolean
language sql stable security definer set search_path = public as $$ select es_jefe() or tiene_permiso('bodega') or es_tecnico_friccion() $$;
grant execute on function es_tecnico_friccion() to authenticated;
grant execute on function ve_friccion() to authenticated;
grant execute on function opera_friccion() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['friccion_trabajos','friccion_ordenes','friccion_insumos'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('grant select on %I to authenticated', t);
    execute format('revoke insert, update, delete on %I from authenticated', t);
  end loop;
end $$;
create policy leer on friccion_trabajos for select to authenticated using ((select rol_actual()) is not null);
create policy leer on friccion_ordenes for select to authenticated using ((select ve_friccion()) or (select tiene_permiso('operar_ot')));
create policy leer on friccion_insumos for select to authenticated using ((select ve_friccion()));
drop policy if exists escribir on friccion_trabajos;
create policy escribir on friccion_trabajos for all to authenticated using ((select es_jefe())) with check ((select es_jefe()));
grant insert, update on friccion_trabajos to authenticated;

-- ------------------------------------------------- Funciones
-- p: { id?, trabajo_id, cantidad, descripcion, orden_trabajo_id?, vehiculo_id?, tecnico_id?, fecha_recibido?, observacion? }
create or replace function guardar_orden_friccion(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_ot ordenes_trabajo; v_tec uuid;
begin
  if not (opera_friccion() or tiene_permiso('operar_ot')) then raise exception 'Las piezas al taller de fricción las envían los jefes, bodega o el técnico de fricción.'; end if;
  if not exists (select 1 from friccion_trabajos where id = nullif(p->>'trabajo_id', '')::uuid) then raise exception 'Elija la pieza y el trabajo.'; end if;
  if nullif(p->>'orden_trabajo_id', '') is not null then
    select * into v_ot from ordenes_trabajo where id = (p->>'orden_trabajo_id')::uuid and not anulado;
    if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  end if;
  v_tec := coalesce(nullif(p->>'tecnico_id', '')::uuid, case when es_tecnico_friccion() then tecnico_actual() end,
                    (select id from tecnicos where especialidad = 'friccion' and activo order by codigo limit 1));
  if nullif(p->>'id', '') is null then
    insert into friccion_ordenes (numero, fecha_recibido, trabajo_id, cantidad, descripcion, origen, orden_trabajo_id, vehiculo_id, tecnico_id, observacion)
    values (siguiente_numero('FR'), coalesce(nullif(p->>'fecha_recibido', '')::date, (now() at time zone 'America/Guayaquil')::date), (p->>'trabajo_id')::uuid,
            coalesce(nullif(p->>'cantidad', '')::int, 1), nullif(trim(p->>'descripcion'), ''), case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), 'bodega') end,
            v_ot.id, coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), v_tec, nullif(trim(p->>'observacion'), ''))
    returning * into v;
  else
    select * into v from friccion_ordenes where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Orden no encontrada.'; end if;
    if v.estado in ('entregado','no_reparable') then raise exception 'La orden % ya está cerrada.', v.numero; end if;
    update friccion_ordenes set trabajo_id = (p->>'trabajo_id')::uuid, cantidad = coalesce(nullif(p->>'cantidad', '')::int, cantidad), descripcion = nullif(trim(p->>'descripcion'), ''),
           orden_trabajo_id = v_ot.id, origen = case when v_ot.id is not null then 'ot' else coalesce(nullif(p->>'origen', ''), case when origen = 'ot' then 'bodega' else origen end) end,
           vehiculo_id = coalesce(v_ot.vehiculo_id, nullif(p->>'vehiculo_id', '')::uuid), tecnico_id = v_tec, observacion = nullif(trim(p->>'observacion'), '')
     where id = v.id returning * into v;
  end if;
  return jsonb_build_object('id', v.id, 'numero', v.numero);
end $$;

-- p_accion: iniciar | terminar | no_reparable | entregar | reabrir.   p: { horas_reales?, motivo?, destino?, articulo_id?, observacion? }
create or replace function avanzar_friccion(p_id uuid, p_accion text, p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_art uuid; v_mov uuid; v_fecha date := (now() at time zone 'America/Guayaquil')::date;
begin
  select * into v from friccion_ordenes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if p_accion in ('iniciar','terminar','no_reparable') then
    if not opera_friccion() then raise exception 'Esto lo registra el técnico de fricción, bodega o los jefes.'; end if;
  end if;
  if p_accion = 'iniciar' then
    if v.estado <> 'recibido' then raise exception 'Solo se inicia una pieza recibida.'; end if;
    update friccion_ordenes set estado = 'en_proceso', iniciado_en = now(),
           tecnico_id = coalesce(tecnico_id, case when es_tecnico_friccion() then tecnico_actual() end) where id = v.id;
  elsif p_accion = 'terminar' then
    if v.estado not in ('recibido','en_proceso') then raise exception 'La pieza no está en proceso.'; end if;
    update friccion_ordenes set estado = 'terminado', iniciado_en = coalesce(iniciado_en, now()), terminado_en = now(), horas_reales = _num(p->>'horas_reales'),
           observacion = coalesce(nullif(trim(p->>'observacion'), ''), observacion) where id = v.id;
  elsif p_accion = 'no_reparable' then
    if v.estado not in ('recibido','en_proceso') then raise exception 'La pieza ya está terminada.'; end if;
    if coalesce(trim(p->>'motivo'), '') = '' then raise exception 'Escriba por qué no se puede reparar.'; end if;
    update friccion_ordenes set estado = 'no_reparable', terminado_en = now(), motivo_no_reparable = trim(p->>'motivo') where id = v.id;
  elsif p_accion = 'entregar' then
    if not (es_jefe() or tiene_permiso('bodega')) then raise exception 'La entrega la registra bodega o los jefes.'; end if;
    if v.estado <> 'terminado' then raise exception 'Solo se entrega una pieza terminada.'; end if;
    if coalesce(p->>'destino', '') = 'ot' then
      if v.orden_trabajo_id is null then raise exception 'Esta orden no tiene OT: entréguela a bodega.'; end if;
      update friccion_ordenes set estado = 'entregado', entregado_en = now(), destino = 'ot' where id = v.id;
    elsif coalesce(p->>'destino', '') = 'bodega' then
      v_art := coalesce(nullif(p->>'articulo_id', '')::uuid, (select articulo_reconstruido_id from friccion_trabajos where id = v.trabajo_id));
      if v_art is null or not exists (select 1 from articulos where id = v_art and not anulado) then
        raise exception 'Elija el artículo del kardex donde entra la pieza reconstruida (o póngalo en el catálogo de fricción).';
      end if;
      if mes_cerrado(v_fecha) then raise exception 'El mes está cerrado en el kardex.'; end if;
      perform set_config('taller.friccion', 'si', true);
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, observacion, origen)
      values (v_fecha, v_art, v.cantidad, 0, v.numero, 'Pieza reconstruida en el taller de fricción ' || v.numero, 'friccion') returning id into v_mov;
      update friccion_ordenes set estado = 'entregado', entregado_en = now(), destino = 'bodega', articulo_destino_id = v_art, movimiento_entrada_id = v_mov where id = v.id;
    else
      raise exception 'Elija si se entrega a la OT o a bodega.';
    end if;
  elsif p_accion = 'reabrir' then
    if not es_jefe() then raise exception 'Reabrir lo hacen los jefes.'; end if;
    if v.estado = 'entregado' and v.destino = 'bodega' then raise exception 'Ya entró a bodega: no se puede reabrir.'; end if;
    if v.estado not in ('terminado','entregado','no_reparable') then raise exception 'La orden no está cerrada.'; end if;
    update friccion_ordenes set estado = 'en_proceso', terminado_en = null, entregado_en = null, destino = null, motivo_no_reparable = null where id = v.id;
  else
    raise exception 'Acción no válida.';
  end if;
  select * into v from friccion_ordenes where id = p_id;
  return jsonb_build_object('id', v.id, 'estado', v.estado);
end $$;

-- Bodega principal despacha insumos a una orden de fricción (sale del kardex). p: { orden_id, articulo_id, cantidad, observacion? }
create or replace function registrar_insumo_friccion(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; v_art uuid := nullif(p->>'articulo_id', '')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid;
        v_fecha date := (now() at time zone 'America/Guayaquil')::date; v_movil text;
begin
  if not tiene_permiso('bodega') then raise exception 'Los insumos los despacha bodega principal.'; end if;
  select * into v from friccion_ordenes where id = nullif(p->>'orden_id', '')::uuid and not anulado;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if v.estado in ('entregado','no_reparable') then raise exception 'La orden % ya está cerrada.', v.numero; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if v_saldo is null then raise exception 'Elija el artículo del kardex.'; end if;
  if v_saldo < v_c then raise exception 'Saldo insuficiente: hay % y se quiere despachar %.', v_saldo, v_c; end if;
  select codigo into v_movil from vehiculos where id = v.vehiculo_id;
  perform set_config('taller.friccion', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, ot_referencia, movil, observacion, origen)
  values (v_fecha, v_art, 0, v_c, v.numero, v_movil, 'Taller de fricción ' || v.numero || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'friccion') returning id into v_mov;
  insert into friccion_insumos (orden_id, articulo_id, cantidad, costo_unitario, movimiento_id) values (v.id, v_art, v_c, _costo_kardex(v_art), v_mov) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo', v_saldo - v_c);
end $$;

create or replace function anular_insumo_friccion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare i friccion_insumos;
begin
  if not tiene_permiso('bodega') then raise exception 'Lo anula bodega principal (vuelve al kardex).'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  select * into i from friccion_insumos where id = p_id and not anulado;
  if i.id is null then raise exception 'Insumo no encontrado.'; end if;
  perform set_config('taller.friccion', 'si', true);
  update movimientos_inventario set anulado = true, anulado_motivo = 'Fricción: ' || trim(p_motivo) where id = i.movimiento_id and not anulado;
  update friccion_insumos set anulado = true, anulado_motivo = trim(p_motivo) where id = i.id;
end $$;

create or replace function anular_orden_friccion(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare v friccion_ordenes; i record;
begin
  if not (es_jefe() or tiene_permiso('bodega')) then raise exception 'La orden la anulan bodega o los jefes.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  select * into v from friccion_ordenes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Orden no encontrada.'; end if;
  if v.movimiento_entrada_id is not null then raise exception 'La pieza ya entró a bodega: no se puede anular la orden.'; end if;
  perform set_config('taller.friccion', 'si', true);
  for i in select * from friccion_insumos where orden_id = v.id and not anulado loop
    update movimientos_inventario set anulado = true, anulado_motivo = 'Orden de fricción anulada: ' || trim(p_motivo) where id = i.movimiento_id and not anulado;
    update friccion_insumos set anulado = true, anulado_motivo = 'Orden anulada: ' || trim(p_motivo) where id = i.id;
  end loop;
  update friccion_ordenes set anulado = true, anulado_motivo = trim(p_motivo) where id = v.id;
end $$;

-- ------------------------------------------------- Vistas e indicadores
create or replace view v_friccion_ordenes as
select f.*, t.pieza, t.nombre as trabajo, t.horas_estandar, tc.codigo as tecnico_codigo, tc.nombres as tecnico,
       o.numero as ot_numero, ve.codigo as vehiculo, a.codigo as articulo_destino_codigo, a.nombre as articulo_destino,
       coalesce(f.terminado_en::date, (now() at time zone 'America/Guayaquil')::date) - f.fecha_recibido as dias,
       (select count(*) from friccion_insumos i where i.orden_id = f.id and not i.anulado) as insumos,
       case when (select tiene_permiso('ver_costos')) then (select round(coalesce(sum(i.cantidad * i.costo_unitario), 0), 2) from friccion_insumos i where i.orden_id = f.id and not i.anulado) end as costo_insumos,
       case when (select tiene_permiso('ver_costos')) then round(t.precio_nuevo * f.cantidad, 2) end as valor_nuevo,
       case when (select tiene_permiso('ver_costos')) and t.precio_nuevo is not null and f.estado = 'entregado'
            then round(t.precio_nuevo * f.cantidad - (select coalesce(sum(i.cantidad * i.costo_unitario), 0) from friccion_insumos i where i.orden_id = f.id and not i.anulado), 2) end as ahorro
  from friccion_ordenes f
  join friccion_trabajos t on t.id = f.trabajo_id
  left join tecnicos tc on tc.id = f.tecnico_id
  left join ordenes_trabajo o on o.id = f.orden_trabajo_id
  left join vehiculos ve on ve.id = f.vehiculo_id
  left join articulos a on a.id = f.articulo_destino_id
 where (select ve_friccion()) or (select tiene_permiso('operar_ot'));
grant select on v_friccion_ordenes to authenticated;

create or replace view v_friccion_insumos as
select i.id, i.orden_id, i.articulo_id, a.codigo, a.nombre, i.cantidad, i.movimiento_id, i.creado_en, u.nombre_completo as registrado_por, i.anulado,
       case when (select tiene_permiso('ver_costos')) then i.costo_unitario end as costo_unitario,
       case when (select tiene_permiso('ver_costos')) then round(i.cantidad * i.costo_unitario, 2) end as costo
  from friccion_insumos i join articulos a on a.id = i.articulo_id left join usuarios u on u.id = i.creado_por
 where (select ve_friccion());
grant select on v_friccion_insumos to authenticated;

create or replace function tablero_friccion(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_costos boolean := tiene_permiso('ver_costos');
begin
  if not ve_friccion() then raise exception 'Sin acceso al taller de fricción.'; end if;
  with f as (
    select v.*, (select coalesce(sum(i.cantidad * i.costo_unitario), 0) from friccion_insumos i where i.orden_id = v.id and not i.anulado) as ci
      from friccion_ordenes v where not v.anulado
  ), per as (
    select f.*, t.pieza, t.nombre as trabajo, t.precio_nuevo, t.horas_estandar from f join friccion_trabajos t on t.id = f.trabajo_id
     where f.fecha_recibido between p_desde and p_hasta or (f.terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  ), term as (
    select * from per where estado in ('terminado','entregado') and (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta
  )
  select jsonb_build_object(
    'recibidas', (select coalesce(sum(cantidad), 0) from per where fecha_recibido between p_desde and p_hasta),
    'terminadas', (select coalesce(sum(cantidad), 0) from term),
    'no_reparables', (select coalesce(sum(cantidad), 0) from per where estado = 'no_reparable' and (terminado_en at time zone 'America/Guayaquil')::date between p_desde and p_hasta),
    'pendientes', (select coalesce(sum(cantidad), 0) from f where estado in ('recibido','en_proceso')),
    'por_entregar', (select coalesce(sum(cantidad), 0) from f where estado = 'terminado'),
    'dias_promedio', (select round(avg((terminado_en at time zone 'America/Guayaquil')::date - fecha_recibido), 1) from term),
    'horas_estandar', (select round(coalesce(sum(horas_estandar * cantidad), 0), 2) from term),
    'horas_reales', (select round(sum(horas_reales), 2) from term),
    'costo_insumos', case when v_costos then (select round(coalesce(sum(ci), 0), 2) from term) end,
    'valor_nuevo', case when v_costos then (select round(coalesce(sum(precio_nuevo * cantidad), 0), 2) from term where precio_nuevo is not null) end,
    'ahorro', case when v_costos then (select round(coalesce(sum(precio_nuevo * cantidad - ci), 0), 2) from term where precio_nuevo is not null) end,
    'sin_precio', (select count(*) from term where precio_nuevo is null),
    'por_pieza', coalesce((select jsonb_agg(x order by x.piezas desc) from (
        select pieza, trabajo, sum(cantidad) as piezas, round(avg((terminado_en at time zone 'America/Guayaquil')::date - fecha_recibido), 1) as dias,
               case when v_costos then round(sum(ci), 2) end as costo, case when v_costos then round(sum(precio_nuevo * cantidad - ci), 2) end as ahorro
          from term group by pieza, trabajo) x), '[]'::jsonb),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(terminado_en at time zone 'America/Guayaquil', 'YYYY-MM') as mes, sum(cantidad) as piezas from term group by 1) x), '[]'::jsonb),
    'no_reparables_motivos', coalesce((select jsonb_agg(x) from (
        select motivo_no_reparable as motivo, sum(cantidad) as piezas from per where estado = 'no_reparable' group by 1 order by 2 desc) x), '[]'::jsonb))
  into r;
  return r;
end $$;

-- ------------------------------------------------- Costo de la OT: suma lo que fricción gastó en insumos para esa OT
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       coalesce(r.mec, 0) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0) + coalesce(fr.v, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0) + coalesce(fr.v, 0), 2) as total,
       coalesce(fr.v, 0) as friccion
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bs on true
  left join lateral (
    select round(sum(case when t.taller = 'mecanica' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as mec,
           round(sum(case when t.taller = 'soldadura' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as sol
      from ot_terceros t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(case when tr.taller = 'mecanica' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as mec,
           round(sum(case when tr.taller = 'soldadura' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as sol,
           round(sum(case when tf.tarifa_hora is null then tt.horas else 0 end), 2) as sin_tarifa
      from ot_trabajos tr join ot_trabajo_tecnicos tt on tt.trabajo_id = tr.id and not tt.anulado
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tr.orden_trabajo_id = o.id and not tr.anulado and tr.estado <> 'no_realizado') mo on true
  left join lateral (select round(sum(i.cantidad * i.costo_unitario), 2) as v from friccion_insumos i join friccion_ordenes f on f.id = i.orden_id
                      where f.orden_trabajo_id = o.id and not f.anulado and not i.anulado) fr on true
 where (select tiene_permiso('ver_costos'));

do $$
declare f text;
begin
  foreach f in array array['guardar_orden_friccion(jsonb)','avanzar_friccion(uuid,text,jsonb)','registrar_insumo_friccion(jsonb)','anular_insumo_friccion(uuid,text)',
                           'anular_orden_friccion(uuid,text)','tablero_friccion(date,date)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- >>>>>>>>>>>>>>>>>>>> 028_claves.sql
-- =====================================================================
-- 028 · Contraseñas
--   El maestro pone y cambia las contraseñas (como hasta ahora).
--   Cada usuario puede cambiar la suya (con su contraseña actual), si el
--   parámetro permitir_cambio_clave = si. Queda registrado quién la cambió y cuándo.
--   Las contraseñas NUNCA se guardan legibles: nadie puede verlas.
-- Se puede correr más de una vez.
-- =====================================================================
alter table usuarios add column if not exists clave_cambiada_en timestamptz;
alter table usuarios add column if not exists clave_cambiada_por text;
alter table usuarios drop constraint if exists usuarios_clave_cambiada_por_check;
alter table usuarios add constraint usuarios_clave_cambiada_por_check check (clave_cambiada_por in ('maestro','usuario'));
comment on column usuarios.clave_cambiada_en is 'Última vez que se cambió la contraseña (no se guarda la contraseña).';
comment on column usuarios.clave_cambiada_por is 'maestro = la puso el maestro; usuario = la cambió la propia persona.';

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('permitir_cambio_clave', 'si', 'texto', 'si = cada usuario puede cambiar su propia contraseña desde su cuenta; no = solo el maestro las cambia.')
on conflict (clave) do nothing;

create or replace function puede_cambiar_mi_clave() returns boolean
language sql stable security definer set search_path = public as $$
  select usuario_actual() is not null and coalesce(lower(parametro_texto('permitir_cambio_clave', 'si')), 'si') in ('si','sí')
$$;

-- La llama la función de Cloudflare después de cambiar la contraseña.
-- Sin p_id: la propia persona. Con p_id: el maestro a otro usuario.
create or replace function registrar_cambio_clave(p_id uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_id is null or p_id = usuario_actual() then
    if usuario_actual() is null then raise exception 'Sesión no válida.'; end if;
    update usuarios set clave_cambiada_en = now(), clave_cambiada_por = 'usuario' where id = usuario_actual();
  else
    if not es_maestro() then raise exception 'Solo el maestro cambia la contraseña de otra persona.'; end if;
    update usuarios set clave_cambiada_en = now(), clave_cambiada_por = 'maestro' where id = p_id;
  end if;
end $$;

revoke all on function puede_cambiar_mi_clave() from public;
revoke all on function registrar_cambio_clave(uuid) from public;
grant execute on function puede_cambiar_mi_clave() to authenticated;
grant execute on function registrar_cambio_clave(uuid) to authenticated;


-- >>>>>>>>>>>>>>>>>>>> 029_clave_proveedor.sql
-- =====================================================================
-- 029 · El proveedor también puede cambiar su contraseña desde su portal.
-- (Después de 028_claves.sql.) Se puede correr más de una vez.
-- =====================================================================
-- El proveedor solo puede usar su portal: se le permiten también las dos funciones de su contraseña.
create or replace function antes_de_cada_consulta() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_ruta text := coalesce(current_setting('request.path', true), '');
begin
  if exists (select 1 from usuarios where id = usuario_actual() and rol = 'proveedor')
     and not (v_ruta like '/rpc/portal\_%' or v_ruta = '/usuarios' or v_ruta in ('/rpc/puede_cambiar_mi_clave', '/rpc/registrar_cambio_clave')) then
    raise exception 'Acceso no permitido para proveedores.' using errcode = '42501';
  end if;
end $$;
notify pgrst, 'reload config';

-- >>>>>>>>>>>>>>>>>>>> 030_ventas_editar.sql
-- =====================================================================
-- 030 · Corrección: editar una cotización de venta ya no intenta borrar sus líneas.
-- Las líneas anteriores se ANULAN (nada se borra) y todo usa solo las vigentes.
-- Se puede correr más de una vez.
-- =====================================================================
alter table ventas_cotizacion_lineas add column if not exists anulado boolean not null default false;
alter table ventas_cotizacion_lineas add column if not exists anulado_motivo text;
alter table ventas_cotizacion_lineas add column if not exists anulado_por uuid references usuarios(id);
alter table ventas_cotizacion_lineas add column if not exists anulado_en timestamptz;
do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then raise exception 'La cotización ya fue enviada: para cambiarla, duplíquela.'; end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = 'borrador', aprobado_por = null, aprobado_en = null
     where id = c.id returning * into c;
    -- Nada se borra: las líneas anteriores se anulan y se vuelven a escribir
    update ventas_cotizacion_lineas set anulado = true, anulado_motivo = 'Reemplazada al editar la cotización' where cotizacion_id = c.id and not anulado;
  else
    if nullif(p->>'cliente_id', '') is null then raise exception 'Elija el cliente.'; end if;
    insert into ventas_cotizaciones (numero, cliente_id, vehiculo_id, vehiculo_texto, contacto, condiciones, observacion, validez_hasta, iva_pct, vendedor_id)
    values (siguiente_numero('CV'), (p->>'cliente_id')::uuid, nullif(p->>'vehiculo_id', '')::uuid, nullif(trim(p->>'vehiculo_texto'), ''), nullif(trim(p->>'contacto'), ''),
            nullif(trim(p->>'condiciones'), ''), nullif(trim(p->>'observacion'), ''),
            (now() at time zone 'America/Guayaquil')::date + parametro_num('venta_validez_dias', 15)::int, v_iva, usuario_actual())
    returning * into c;
  end if;
  if jsonb_array_length(coalesce(p->'lineas', '[]')) = 0 then raise exception 'Agregue al menos una línea.'; end if;
  for x in select * from jsonb_array_elements(p->'lineas') loop
    i := i + 1;
    v_cant := _num(x->>'cantidad'); v_desc := coalesce(_num(x->>'descuento_pct'), 0); v_horas := null; v_art := null; v_inv_id := null;
    if coalesce(v_cant, 0) <= 0 then raise exception 'Línea %: escriba la cantidad.', i; end if;
    if v_desc < 0 or v_desc >= 100 then raise exception 'Línea %: descuento no válido.', i; end if;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = (x->>'articulo_id')::uuid;
      if v_art.id is null then raise exception 'Línea %: artículo no encontrado.', i; end if;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      if v_costo <= 0 then raise exception 'Línea %: % no tiene costo en el kardex; pida a bodega que lo registre antes de cotizarlo.', i, v_art.nombre; end if;
      v_desc_txt := v_art.codigo || ' · ' || v_art.nombre;
    elsif x->>'tipo' = 'trabajo' then
      select i2.*, s.taller, s.nombre as sistema into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = (x->>'intervencion_id')::uuid;
      if v_inv.id is null then raise exception 'Línea %: trabajo no encontrado.', i; end if;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      v_horas := v_inv.horas_estandar; v_inv_id := v_inv.id;
      v_costo := round(v_inv.horas_estandar * costo_hora_venta(v_inv.taller), 4);
      if v_costo <= 0 then raise exception 'Falta el costo de la hora de %: póngalo en Maestros → Parámetros (venta_costo_hora_%) o en las tarifas de los técnicos.', v_inv.taller, v_inv.taller; end if;
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    if x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_l.margen_objetivo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := _precio_con_margen(v_costo, v_l.margen_minimo);
    end if;
    v_pu := round(v_lista * (1 - v_desc / 100), 2);
    if v_pu < v_min then
      raise exception 'Línea % (%): con % %% de descuento el precio ($%) queda debajo del mínimo rentable ($%). Descuento máximo: % %%.',
        i, v_desc_txt, v_desc, v_pu, v_min, floor((1 - v_min / v_lista) * 1000) / 10;
    end if;
    if v_desc > 0 then v_hay_desc := true; end if;
    insert into ventas_cotizacion_lineas (cotizacion_id, orden, tipo, articulo_id, intervencion_id, linea_venta_id, descripcion, cantidad, horas,
                                          costo_unitario, precio_lista, precio_minimo, descuento_pct, precio_unitario, subtotal)
    values (c.id, i, x->>'tipo', v_art.id, v_inv_id, v_l.id, coalesce(nullif(trim(x->>'descripcion'), ''), v_desc_txt), v_cant, v_horas,
            v_costo, v_lista, v_min, v_desc, v_pu, round(v_pu * v_cant, 2));
  end loop;
  update ventas_cotizaciones q set
         subtotal_lista = s.lista, descuento = s.lista - s.sub, subtotal = s.sub, iva = round(s.sub * q.iva_pct / 100, 2), total = s.sub + round(s.sub * q.iva_pct / 100, 2),
         costo = s.costo, con_descuento = v_hay_desc
    from (select round(sum(precio_lista * cantidad), 2) lista, sum(subtotal) sub, round(sum(costo_unitario * cantidad), 2) costo
            from ventas_cotizacion_lineas where cotizacion_id = c.id and not anulado) s
   where q.id = c.id returning q.* into c;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

create or replace view v_ventas_lineas as
select l.id, l.cotizacion_id, l.orden, l.tipo, l.articulo_id, l.intervencion_id, l.linea_venta_id, lv.nombre as linea, l.descripcion, l.cantidad, l.horas,
       l.precio_lista, l.precio_minimo, l.descuento_pct, l.precio_unitario, l.subtotal,
       case when (select tiene_permiso('ver_costos')) then l.costo_unitario end as costo_unitario,
       round(case when l.precio_lista > 0 then (1 - l.precio_minimo / l.precio_lista) * 100 end, 1) as descuento_maximo_pct
  from ventas_cotizacion_lineas l left join lineas_venta lv on lv.id = l.linea_venta_id
 where not l.anulado and (select ve_ventas());
grant select on v_ventas_lineas to authenticated;

create or replace function tablero_ventas(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with q as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta)
  select case when ve_ventas() then jsonb_build_object(
    'cotizaciones', (select count(*) from q), 'cotizado', (select coalesce(sum(subtotal), 0) from q),
    'aceptadas', (select count(*) from q where estado in ('aceptada','facturada')), 'aceptado', (select coalesce(sum(subtotal), 0) from q where estado in ('aceptada','facturada')),
    'rechazadas', (select count(*) from q where estado = 'rechazada'),
    'por_aprobar', (select count(*) from ventas_cotizaciones where estado = 'por_aprobar' and not anulado),
    'por_facturar', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where estado = 'aceptada' and not anulado),
    'facturado', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado = 'facturada' and factura_fecha between p_desde and p_hasta),
    'margen_pct', case when tiene_permiso('ver_costos') then (select round((sum(subtotal) - sum(costo)) / nullif(sum(subtotal), 0) * 100, 1) from q where estado in ('aceptada','facturada')) end,
    'descuento', (select coalesce(sum(descuento), 0) from q),
    'por_cliente', (select coalesce(jsonb_agg(x order by x.cotizado desc), '[]') from (select cl.nombre as cliente, count(*) n, sum(q.subtotal) cotizado,
                     sum(q.subtotal) filter (where q.estado in ('aceptada','facturada')) aceptado from q join clientes cl on cl.id = q.cliente_id group by cl.nombre) x),
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id and not l.anulado
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;

-- >>>>>>>>>>>>>>>>>>>> 031_ventas_finalizar.sql
-- =====================================================================
-- 031 · Ventas: finalizar con la guía de Syscompsa y el correo de reporte para descuento.
--   aceptada / facturada → FINALIZADA (con el número de guía de Syscompsa; queda cerrada).
--   Se anota el correo al que se reportó la venta para el descuento.
-- Se puede correr más de una vez.
-- =====================================================================
alter table ventas_cotizaciones drop constraint if exists ventas_cotizaciones_estado_check;
alter table ventas_cotizaciones add constraint ventas_cotizaciones_estado_check check (estado in ('borrador','por_aprobar','enviada','aceptada','rechazada','facturada','finalizada'));
alter table ventas_cotizaciones add column if not exists guia_syscompsa text;
alter table ventas_cotizaciones add column if not exists correo_descuento text;
alter table ventas_cotizaciones add column if not exists finalizada_en timestamptz;
alter table ventas_cotizaciones add column if not exists finalizada_por uuid references usuarios(id);
comment on column ventas_cotizaciones.guia_syscompsa is 'Número de guía del Syscompsa con el que se cierra la venta (al ponerla queda FINALIZADA).';
comment on column ventas_cotizaciones.correo_descuento is 'Correo al que se reportó la venta para el descuento.';
create unique index if not exists ventas_guia_syscompsa on ventas_cotizaciones (upper(trim(guia_syscompsa))) where guia_syscompsa is not null and not anulado;

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('venta_correo_descuento', '', 'texto', 'Ventas: correo al que normalmente se reporta una venta para el descuento (se propone al finalizar; se puede cambiar en cada venta).')
on conflict (clave) do nothing;

create or replace function finalizar_venta(p_id uuid, p_guia text, p_correo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; v_correo text := nullif(lower(trim(p_correo)), '');
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas (o el maestro / gerente).'; end if;
  if coalesce(trim(p_guia), '') = '' then raise exception 'Escriba el número de guía del Syscompsa.'; end if;
  if v_correo is not null and v_correo !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'El correo “%” no es válido.', p_correo; end if;
  select * into c from ventas_cotizaciones where id = p_id and not anulado for update;
  if c.id is null then raise exception 'Cotización no encontrada.'; end if;
  if c.estado not in ('aceptada','facturada') then raise exception 'Solo se finaliza una venta aceptada por el cliente (o ya facturada).'; end if;
  if exists (select 1 from ventas_cotizaciones where upper(trim(guia_syscompsa)) = upper(trim(p_guia)) and id <> c.id and not anulado) then
    raise exception 'La guía % ya está en la venta %.', trim(p_guia), (select numero from ventas_cotizaciones where upper(trim(guia_syscompsa)) = upper(trim(p_guia)) and id <> c.id and not anulado limit 1);
  end if;
  update ventas_cotizaciones set estado = 'finalizada', guia_syscompsa = trim(p_guia), correo_descuento = v_correo, finalizada_en = now(), finalizada_por = usuario_actual() where id = c.id;
end $$;
revoke all on function finalizar_venta(uuid, text, text) from public;
grant execute on function finalizar_venta(uuid, text, text) to authenticated;

-- Una venta finalizada ya no se anula ni se factura de nuevo.
create or replace function anular_cotizacion_venta(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('ventas') then raise exception 'Solo Ventas.'; end if;
  if coalesce(trim(p_motivo), '') = '' then raise exception 'Escriba el motivo.'; end if;
  update ventas_cotizaciones set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and estado not in ('facturada','finalizada') and not anulado;
  if not found then raise exception 'No se puede anular (ya facturada o finalizada, o no existe).'; end if;
end $$;

create or replace view v_ventas_cotizaciones as
select q.id, q.numero, q.fecha, q.cliente_id, cl.nombre as cliente, cl.ruc as cliente_ruc, cl.tipo as cliente_tipo, cl.telefono as cliente_telefono, cl.correo as cliente_correo, cl.direccion as cliente_direccion,
       q.vehiculo_id, coalesce(ve.codigo || coalesce(' · ' || ve.placa, ''), q.vehiculo_texto) as vehiculo, q.vehiculo_texto, q.contacto, q.validez_hasta,
       case when q.estado = 'enviada' and q.validez_hasta < (now() at time zone 'America/Guayaquil')::date then 'vencida' else q.estado end as estado_vista,
       q.estado, q.condiciones, q.observacion, q.iva_pct, q.subtotal_lista, q.descuento, q.subtotal, q.iva, q.total, q.con_descuento,
       case when (select tiene_permiso('ver_costos')) then q.costo end as costo,
       case when (select tiene_permiso('ver_costos')) and q.subtotal > 0 then round((q.subtotal - q.costo) / q.subtotal * 100, 1) end as margen_pct,
       q.aprobado_en, ua.nombre_completo as aprobado_por, q.comentario_aprobacion, q.enviada_en, q.respuesta_en, q.motivo_rechazo,
       q.orden_trabajo_id, o.numero as ot_numero, q.factura_numero, q.factura_fecha, uv.nombre_completo as vendedor, q.anulado, q.anulado_motivo, q.creado_en,
       q.guia_syscompsa, q.correo_descuento, q.finalizada_en, uf.nombre_completo as finalizada_por
  from ventas_cotizaciones q join clientes cl on cl.id = q.cliente_id left join vehiculos ve on ve.id = q.vehiculo_id
  left join ordenes_trabajo o on o.id = q.orden_trabajo_id left join usuarios ua on ua.id = q.aprobado_por left join usuarios uv on uv.id = q.vendedor_id left join usuarios uf on uf.id = q.finalizada_por
 where (select ve_ventas());

create or replace function tablero_ventas(p_desde date, p_hasta date) returns jsonb
language sql stable security definer set search_path = public as $$
  with q as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta)
  select case when ve_ventas() then jsonb_build_object(
    'cotizaciones', (select count(*) from q), 'cotizado', (select coalesce(sum(subtotal), 0) from q),
    'aceptadas', (select count(*) from q where estado in ('aceptada','facturada','finalizada')), 'aceptado', (select coalesce(sum(subtotal), 0) from q where estado in ('aceptada','facturada','finalizada')),
    'rechazadas', (select count(*) from q where estado = 'rechazada'),
    'por_aprobar', (select count(*) from ventas_cotizaciones where estado = 'por_aprobar' and not anulado),
    'por_facturar', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where estado = 'aceptada' and not anulado),
    'facturado', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('facturada','finalizada') and factura_fecha between p_desde and p_hasta),
    'margen_pct', case when tiene_permiso('ver_costos') then (select round((sum(subtotal) - sum(costo)) / nullif(sum(subtotal), 0) * 100, 1) from q where estado in ('aceptada','facturada','finalizada')) end,
    'descuento', (select coalesce(sum(descuento), 0) from q),
    'por_cliente', (select coalesce(jsonb_agg(x order by x.cotizado desc), '[]') from (select cl.nombre as cliente, count(*) n, sum(q.subtotal) cotizado,
                     sum(q.subtotal) filter (where q.estado in ('aceptada','facturada','finalizada')) aceptado from q join clientes cl on cl.id = q.cliente_id group by cl.nombre) x),
    'por_linea', (select coalesce(jsonb_agg(x order by x.venta desc), '[]') from (select lv.nombre as linea, sum(l.subtotal) venta from q join ventas_cotizacion_lineas l on l.cotizacion_id = q.id and not l.anulado
                     join lineas_venta lv on lv.id = l.linea_venta_id where q.estado in ('aceptada','facturada','finalizada') group by lv.nombre) x),
    'motivos_rechazo', (select coalesce(jsonb_agg(x), '[]') from (select numero, motivo_rechazo from q where estado = 'rechazada' order by fecha desc limit 20) x)) end
$$;


-- >>>>>>>>>>>>>>>>>>>> 032_ventas_tarifas.sql
-- =====================================================================
-- 032 · Ventas: tarifas por tipo de cliente, mano de obra a precio fijo por hora y reporte de ventas.
--   · Mano de obra = horas estándar × precio de la hora de la tarifa (ese precio YA trae la ganancia).
--     Para el descuento, el mínimo es el costo interno de la hora con el margen mínimo de la línea.
--   · Tarifas (tipos de cliente): precio por hora de mecánica y de soldadura, y márgenes propios por
--     línea (si no se ponen, se usan los generales de Líneas y márgenes). Cada cliente tiene su tarifa.
--   · reporte_ventas(): ventas, costo de venta, utilidad, margen y más, por mes, línea, tarifa,
--     cliente, vendedor y artículo/trabajo.
-- Se puede correr más de una vez.
-- =====================================================================
create table if not exists ventas_tarifas (
  id                     uuid primary key default gen_random_uuid(),
  nombre                 text not null,
  precio_hora_mecanica   numeric(10,2) not null default 15 check (precio_hora_mecanica >= 0),
  precio_hora_soldadura  numeric(10,2) not null default 15 check (precio_hora_soldadura >= 0),
  por_defecto            boolean not null default false,
  observacion            text,
  orden                  int not null default 0,
  activo                 boolean not null default true,
  creado_en              timestamptz not null default now(),
  creado_por             uuid references usuarios(id),
  actualizado_en         timestamptz,
  actualizado_por        uuid references usuarios(id)
);
create unique index if not exists ventas_tarifas_nombre on ventas_tarifas (upper(nombre));
create unique index if not exists ventas_tarifas_defecto on ventas_tarifas (por_defecto) where por_defecto;
comment on table ventas_tarifas is 'Tarifas de venta por tipo de cliente: precio de la hora de mano de obra (ya con ganancia) y márgenes propios por línea.';

create table if not exists ventas_tarifa_margenes (
  id               uuid primary key default gen_random_uuid(),
  tarifa_id        uuid not null references ventas_tarifas(id),
  linea_venta_id   uuid not null references lineas_venta(id),
  margen_objetivo  numeric(5,2) check (margen_objetivo is null or (margen_objetivo >= 0 and margen_objetivo < 95)),
  margen_minimo    numeric(5,2) check (margen_minimo is null or (margen_minimo >= 0 and margen_minimo < 95)),
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  unique (tarifa_id, linea_venta_id),
  check (margen_minimo is null or margen_objetivo is null or margen_minimo <= margen_objetivo)
);
comment on table ventas_tarifa_margenes is 'Margen propio de una línea en una tarifa. Vacío = el margen general de la línea.';

insert into ventas_tarifas (nombre, precio_hora_mecanica, precio_hora_soldadura, por_defecto, orden)
select * from (values ('EMPRESAS', 15, 15, true, 1), ('PARTICULARES', 15, 15, false, 2)) x(n, m, s, d, o)
 where not exists (select 1 from ventas_tarifas);

alter table clientes add column if not exists tarifa_id uuid references ventas_tarifas(id);
comment on column clientes.tarifa_id is 'Tarifa de venta (tipo de cliente). Vacío = la tarifa por defecto.';
update clientes set tarifa_id = (select id from ventas_tarifas where nombre = 'PARTICULARES') where tarifa_id is null and tipo = 'particular';
alter table ventas_cotizaciones add column if not exists tarifa_id uuid references ventas_tarifas(id);

create or replace function tg_ventas_tarifa() returns trigger
language plpgsql as $$
begin
  new.nombre := upper(trim(new.nombre));
  if new.nombre = '' then raise exception 'Falta el nombre de la tarifa.'; end if;
  return new;
end $$;
drop trigger if exists t3_ventas_tarifa on ventas_tarifas;
create trigger t3_ventas_tarifa before insert or update on ventas_tarifas for each row execute function tg_ventas_tarifa();

do $$ begin perform aplicar_reglas_comunes(); end $$;

do $$
declare t text;
begin
  foreach t in array array['ventas_tarifas','ventas_tarifa_margenes'] loop
    execute format('alter table %I enable row level security', t);
    execute format('drop policy if exists leer on %I', t);
    execute format('create policy leer on %I for select to authenticated using ((select rol_actual()) is not null)', t);
    execute format('drop policy if exists escribir on %I', t);
    execute format('create policy escribir on %I for all to authenticated using ((select es_maestro())) with check ((select es_maestro()))', t);
    execute format('grant select, insert, update on %I to authenticated', t);
  end loop;
end $$;

create or replace function _tarifa_cliente(p_cliente uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select t.id from clientes c join ventas_tarifas t on t.id = c.tarifa_id and t.activo where c.id = p_cliente),
                  (select id from ventas_tarifas where por_defecto and activo limit 1),
                  (select id from ventas_tarifas where activo order by orden limit 1))
$$;

-- Márgenes de una línea en una tarifa (el propio de la tarifa o el general).
create or replace function _margenes_tarifa(p_tarifa uuid, p_linea uuid, out objetivo numeric, out minimo numeric)
language sql stable security definer set search_path = public as $$
  select coalesce(m.margen_objetivo, l.margen_objetivo), coalesce(m.margen_minimo, l.margen_minimo)
    from lineas_venta l left join ventas_tarifa_margenes m on m.linea_venta_id = l.id and m.tarifa_id = p_tarifa
   where l.id = p_linea
$$;

-- Trabajos del catálogo con el precio de la tarifa por defecto (en la cotización se recalcula con la del cliente).
create or replace view v_trabajos_venta as
select i.id, s.taller, s.nombre as sistema, i.nombre, i.horas_estandar, l.id as linea_id, l.nombre as linea,
       _redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end) as precio_lista,
       least(_redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end),
             case when costo_hora_venta(s.taller) > 0 then _precio_con_margen(i.horas_estandar * costo_hora_venta(s.taller), l.margen_minimo)
                  else _redondeo_venta(i.horas_estandar * case when s.taller = 'soldadura' then t.precio_hora_soldadura else t.precio_hora_mecanica end) end) as precio_minimo,
       case when (select tiene_permiso('ver_costos')) then round(i.horas_estandar * costo_hora_venta(s.taller), 2) end as costo
  from intervenciones i join sistemas s on s.id = i.sistema_id
  join lineas_venta l on l.codigo = case when s.taller = 'soldadura' then 'MOS' else 'MOM' end
  cross join lateral (select * from ventas_tarifas where id = _tarifa_cliente(null)) t
 where i.activo and s.activo and (select tiene_permiso('ventas') or es_jefe());
grant select on v_trabajos_venta to authenticated;

-- Precios de una lista de artículos/trabajos para un cliente (su tarifa). p_items: [{tipo, id}]
create or replace function precios_venta(p_cliente uuid, p_items jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tar ventas_tarifas; x jsonb; r jsonb := '[]'::jsonb; v_l lineas_venta; v_costo numeric; v_mo numeric; v_mm numeric; v_lista numeric; v_min numeric; v_inv record; v_art articulos;
begin
  if not (tiene_permiso('ventas') or es_jefe()) then raise exception 'Solo Ventas.'; end if;
  select * into v_tar from ventas_tarifas where id = _tarifa_cliente(p_cliente);
  for x in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    v_lista := null; v_min := null;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = nullif(x->>'id', '')::uuid;
      continue when v_art.id is null;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
      v_lista := _precio_con_margen(v_costo, v_mo); v_min := least(v_lista, _precio_con_margen(v_costo, v_mm));
    elsif x->>'tipo' = 'trabajo' then
      select i2.horas_estandar, s.taller into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = nullif(x->>'id', '')::uuid;
      continue when v_inv.horas_estandar is null;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
      v_costo := v_inv.horas_estandar * costo_hora_venta(v_inv.taller);
      v_lista := _redondeo_venta(v_inv.horas_estandar * case when v_inv.taller = 'soldadura' then v_tar.precio_hora_soldadura else v_tar.precio_hora_mecanica end);
      v_min := case when v_costo > 0 then least(v_lista, _precio_con_margen(v_costo, v_mm)) else v_lista end;
    end if;
    if v_lista is not null then r := r || jsonb_build_object('tipo', x->>'tipo', 'id', x->>'id', 'precio_lista', v_lista, 'precio_minimo', v_min); end if;
  end loop;
  return jsonb_build_object('tarifa', v_tar.nombre, 'tarifa_id', v_tar.id, 'precio_hora_mecanica', v_tar.precio_hora_mecanica, 'precio_hora_soldadura', v_tar.precio_hora_soldadura, 'items', r);
end $$;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
        v_tar ventas_tarifas; v_mo numeric; v_mm numeric;
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then raise exception 'La cotización ya fue enviada: para cambiarla, duplíquela.'; end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = 'borrador', aprobado_por = null, aprobado_en = null
     where id = c.id returning * into c;
    -- Nada se borra: las líneas anteriores se anulan y se vuelven a escribir
    update ventas_cotizacion_lineas set anulado = true, anulado_motivo = 'Reemplazada al editar la cotización' where cotizacion_id = c.id and not anulado;
  else
    if nullif(p->>'cliente_id', '') is null then raise exception 'Elija el cliente.'; end if;
    insert into ventas_cotizaciones (numero, cliente_id, vehiculo_id, vehiculo_texto, contacto, condiciones, observacion, validez_hasta, iva_pct, vendedor_id)
    values (siguiente_numero('CV'), (p->>'cliente_id')::uuid, nullif(p->>'vehiculo_id', '')::uuid, nullif(trim(p->>'vehiculo_texto'), ''), nullif(trim(p->>'contacto'), ''),
            nullif(trim(p->>'condiciones'), ''), nullif(trim(p->>'observacion'), ''),
            (now() at time zone 'America/Guayaquil')::date + parametro_num('venta_validez_dias', 15)::int, v_iva, usuario_actual())
    returning * into c;
  end if;
  -- La tarifa sale del tipo de cliente
  select * into v_tar from ventas_tarifas where id = _tarifa_cliente(c.cliente_id);
  update ventas_cotizaciones set tarifa_id = v_tar.id where id = c.id;
  if jsonb_array_length(coalesce(p->'lineas', '[]')) = 0 then raise exception 'Agregue al menos una línea.'; end if;
  for x in select * from jsonb_array_elements(p->'lineas') loop
    i := i + 1;
    v_cant := _num(x->>'cantidad'); v_desc := coalesce(_num(x->>'descuento_pct'), 0); v_horas := null; v_art := null; v_inv_id := null;
    if coalesce(v_cant, 0) <= 0 then raise exception 'Línea %: escriba la cantidad.', i; end if;
    if v_desc < 0 or v_desc >= 100 then raise exception 'Línea %: descuento no válido.', i; end if;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = (x->>'articulo_id')::uuid;
      if v_art.id is null then raise exception 'Línea %: artículo no encontrado.', i; end if;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      if v_costo <= 0 then raise exception 'Línea %: % no tiene costo en el kardex; pida a bodega que lo registre antes de cotizarlo.', i, v_art.nombre; end if;
      v_desc_txt := v_art.codigo || ' · ' || v_art.nombre;
    elsif x->>'tipo' = 'trabajo' then
      select i2.*, s.taller, s.nombre as sistema into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = (x->>'intervencion_id')::uuid;
      if v_inv.id is null then raise exception 'Línea %: trabajo no encontrado.', i; end if;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      v_horas := v_inv.horas_estandar; v_inv_id := v_inv.id;
      v_costo := round(v_inv.horas_estandar * costo_hora_venta(v_inv.taller), 4);
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
    if x->>'tipo' = 'trabajo' then
      -- Mano de obra: horas × precio de la hora de la tarifa (ya incluye la ganancia). El mínimo para descuento sale del costo interno y el margen mínimo.
      v_lista := greatest(_redondeo_venta(v_horas * case when v_inv.taller = 'soldadura' then v_tar.precio_hora_soldadura else v_tar.precio_hora_mecanica end),
                          coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      if v_lista <= 0 then raise exception 'Falta el precio de la hora de % en la tarifa %.', v_inv.taller, v_tar.nombre; end if;
      v_min := case when v_costo > 0 then least(v_lista, _precio_con_margen(v_costo, v_mm)) else v_lista end;
    elsif x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_mo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := least(v_lista, _precio_con_margen(v_costo, v_mm));
    end if;
    v_pu := round(v_lista * (1 - v_desc / 100), 2);
    if v_pu < v_min then
      raise exception 'Línea % (%): con % %% de descuento el precio ($%) queda debajo del mínimo rentable ($%). Descuento máximo: % %%.',
        i, v_desc_txt, v_desc, v_pu, v_min, floor((1 - v_min / v_lista) * 1000) / 10;
    end if;
    if v_desc > 0 then v_hay_desc := true; end if;
    insert into ventas_cotizacion_lineas (cotizacion_id, orden, tipo, articulo_id, intervencion_id, linea_venta_id, descripcion, cantidad, horas,
                                          costo_unitario, precio_lista, precio_minimo, descuento_pct, precio_unitario, subtotal)
    values (c.id, i, x->>'tipo', v_art.id, v_inv_id, v_l.id, coalesce(nullif(trim(x->>'descripcion'), ''), v_desc_txt), v_cant, v_horas,
            v_costo, v_lista, v_min, v_desc, v_pu, round(v_pu * v_cant, 2));
  end loop;
  update ventas_cotizaciones q set
         subtotal_lista = s.lista, descuento = s.lista - s.sub, subtotal = s.sub, iva = round(s.sub * q.iva_pct / 100, 2), total = s.sub + round(s.sub * q.iva_pct / 100, 2),
         costo = s.costo, con_descuento = v_hay_desc
    from (select round(sum(precio_lista * cantidad), 2) lista, sum(subtotal) sub, round(sum(costo_unitario * cantidad), 2) costo
            from ventas_cotizacion_lineas where cotizacion_id = c.id and not anulado) s
   where q.id = c.id returning q.* into c;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento);
end $$;

-- ------------------------------------------------- Reporte de ventas
-- Venta = cotización aceptada, facturada o finalizada; se cuenta en la fecha en que el cliente aceptó.
create or replace function reporte_ventas(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb; v_c boolean := tiene_permiso('ver_costos');
begin
  if not ve_ventas() then raise exception 'Sin acceso a ventas.'; end if;
  with cot as (select * from ventas_cotizaciones where not anulado and fecha between p_desde and p_hasta),
  v as (
    select q.*, coalesce((q.respuesta_en at time zone 'America/Guayaquil')::date, q.fecha) as fecha_venta
      from ventas_cotizaciones q
     where not q.anulado and q.estado in ('aceptada','facturada','finalizada')
       and coalesce((q.respuesta_en at time zone 'America/Guayaquil')::date, q.fecha) between p_desde and p_hasta
  ), l as (
    select v.id as cot_id, v.numero, v.fecha_venta, v.cliente_id, v.tarifa_id, v.vendedor_id, li.*, li.costo_unitario * li.cantidad as costo_linea,
           li.precio_lista * li.cantidad as lista_linea
      from v join ventas_cotizacion_lineas li on li.cotizacion_id = v.id and not li.anulado
  ), tot as (select coalesce(sum(subtotal), 0) as venta, coalesce(sum(costo_linea), 0) as costo, coalesce(sum(lista_linea), 0) as lista from l)
  select jsonb_build_object(
    'costos', v_c,
    'ventas', (select count(*) from v),
    'venta', (select round(venta, 2) from tot),
    'costo', case when v_c then (select round(costo, 2) from tot) end,
    'utilidad', case when v_c then (select round(venta - costo, 2) from tot) end,
    'margen_pct', case when v_c then (select round((venta - costo) / nullif(venta, 0) * 100, 1) from tot) end,
    'markup_pct', case when v_c then (select round((venta - costo) / nullif(costo, 0) * 100, 1) from tot) end,
    'precio_lista', (select round(lista, 2) from tot),
    'descuento', (select round(lista - venta, 2) from tot),
    'descuento_pct', (select round((lista - venta) / nullif(lista, 0) * 100, 1) from tot),
    'ticket_promedio', (select round(avg(subtotal), 2) from v),
    'iva', (select coalesce(sum(iva), 0) from v), 'total_con_iva', (select coalesce(sum(total), 0) from v),
    'horas_mo', (select coalesce(sum(horas * cantidad), 0) from l where tipo = 'trabajo'),
    'venta_mo', (select coalesce(sum(subtotal), 0) from l where tipo = 'trabajo'),
    'precio_hora_promedio', (select round(sum(subtotal) / nullif(sum(horas * cantidad), 0), 2) from l where tipo = 'trabajo'),
    'cotizaciones', (select count(*) from cot), 'cotizado', (select coalesce(sum(subtotal), 0) from cot),
    'cerradas', (select count(*) from cot where estado in ('aceptada','facturada','finalizada')),
    'rechazadas', (select count(*) from cot where estado = 'rechazada'),
    'tasa_cierre', (select round(count(*) filter (where estado in ('aceptada','facturada','finalizada'))::numeric
                                 / nullif(count(*) filter (where estado in ('aceptada','facturada','finalizada','rechazada')), 0) * 100, 1) from cot),
    'dias_para_aceptar', (select round(avg(fecha_venta - fecha), 1) from v),
    'dias_para_finalizar', (select round(avg((finalizada_en at time zone 'America/Guayaquil')::date - fecha_venta), 1) from v where finalizada_en is not null),
    'por_finalizar', (select count(*) from ventas_cotizaciones where not anulado and estado in ('aceptada','facturada')),
    'por_finalizar_valor', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('aceptada','facturada')),
    'en_negociacion', (select coalesce(sum(subtotal), 0) from ventas_cotizaciones where not anulado and estado in ('enviada','por_aprobar') and validez_hasta >= current_date),
    'por_mes', coalesce((select jsonb_agg(x order by x.mes) from (
        select to_char(fecha_venta, 'YYYY-MM') as mes, count(distinct cot_id) as ventas, round(sum(subtotal), 2) as venta,
               case when v_c then round(sum(costo_linea), 2) end as costo, case when v_c then round(sum(subtotal) - sum(costo_linea), 2) end as utilidad
          from l group by 1) x), '[]'::jsonb),
    'por_linea', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(lv.nombre, 'Sin línea') as linea, round(sum(l.subtotal), 2) as venta, round(sum(l.lista_linea) - sum(l.subtotal), 2) as descuento,
               case when v_c then round(sum(l.costo_linea), 2) end as costo, case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct,
               round(sum(l.subtotal) / nullif((select venta from tot), 0) * 100, 1) as participacion
          from l left join lineas_venta lv on lv.id = l.linea_venta_id group by 1) x), '[]'::jsonb),
    'por_tarifa', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(t.nombre, 'SIN TARIFA') as tarifa, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct
          from l left join ventas_tarifas t on t.id = l.tarifa_id group by 1) x), '[]'::jsonb),
    'por_cliente', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select cl.nombre as cliente, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad,
               case when v_c then round((sum(l.subtotal) - sum(l.costo_linea)) / nullif(sum(l.subtotal), 0) * 100, 1) end as margen_pct
          from l join clientes cl on cl.id = l.cliente_id group by cl.nombre order by 3 desc limit 20) x), '[]'::jsonb),
    'por_vendedor', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select coalesce(u.nombre_completo, '—') as vendedor, count(distinct l.cot_id) as ventas, round(sum(l.subtotal), 2) as venta,
               round(sum(l.lista_linea) - sum(l.subtotal), 2) as descuento,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad
          from l left join usuarios u on u.id = l.vendedor_id group by 1) x), '[]'::jsonb),
    'top_items', coalesce((select jsonb_agg(x order by x.venta desc) from (
        select l.descripcion, l.tipo, round(sum(l.cantidad), 2) as cantidad, round(sum(l.subtotal), 2) as venta,
               case when v_c then round(sum(l.subtotal) - sum(l.costo_linea), 2) end as utilidad
          from l group by l.descripcion, l.tipo order by 4 desc limit 15) x), '[]'::jsonb),
    'detalle', coalesce((select jsonb_agg(x order by x.fecha_venta desc, x.numero desc) from (
        select v.numero, v.fecha_venta, cl.nombre as cliente, t.nombre as tarifa, v.estado, v.guia_syscompsa, v.factura_numero, u.nombre_completo as vendedor,
               v.subtotal, v.descuento, case when v_c then v.costo end as costo, case when v_c then round(v.subtotal - v.costo, 2) end as utilidad,
               case when v_c then round((v.subtotal - v.costo) / nullif(v.subtotal, 0) * 100, 1) end as margen_pct
          from v join clientes cl on cl.id = v.cliente_id left join ventas_tarifas t on t.id = v.tarifa_id left join usuarios u on u.id = v.vendedor_id) x), '[]'::jsonb),
    'motivos_rechazo', coalesce((select jsonb_agg(x) from (select numero, motivo_rechazo from cot where estado = 'rechazada' order by fecha desc limit 20) x), '[]'::jsonb))
  into r;
  return r;
end $$;

do $$
declare f text;
begin
  foreach f in array array['precios_venta(uuid,jsonb)','reporte_ventas(date,date)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['_tarifa_cliente(uuid)','_margenes_tarifa(uuid,uuid)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- >>>>>>>>>>>>>>>>>>>> 033_bodegas_y_mas.sql
-- =====================================================================
-- 033 · Bodega de controlistas, nombre comercial de proveedores, proveedor en la
--       solicitud de reparación, revisión del técnico, repuestos entre unidades y
--       salidas masivas para el S3 del Syscompsa.
-- Se puede correr más de una vez.
-- =====================================================================

-- ------------------------------------------------- 1. Proveedores: nombre comercial (ej. VERGARA OTTO LUGO = TRUCKING)
alter table proveedores add column if not exists nombre_comercial text;
comment on column proveedores.nombre_comercial is 'Nombre con el que se conoce al proveedor (ej. TRUCKING para VERGARA OTTO LUGO). Sirve para buscarlo.';
create index if not exists proveedores_nombre_comercial on proveedores (upper(nombre_comercial));

-- ------------------------------------------------- 2. Solicitud de reparación: a qué proveedor se manda
alter table compras_solicitudes add column if not exists proveedor_id uuid references proveedores(id);
comment on column compras_solicitudes.proveedor_id is 'Proveedor elegido al pedir (en reparaciones: a quién se manda la pieza). Se propone al cotizar.';
create or replace function asignar_proveedor_solicitud(p_id uuid, p_proveedor uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes;
begin
  if not (tiene_permiso('compras') or tiene_permiso('operar_ot') or tiene_permiso('bodega')) then raise exception 'Su usuario no puede cambiar la solicitud.'; end if;
  select * into v from compras_solicitudes where id = p_id and not anulado for update;
  if v.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud % ya está aprobada: el proveedor sale de la cotización elegida.', v.numero; end if;
  if p_proveedor is not null and not exists (select 1 from proveedores where id = p_proveedor and activo) then raise exception 'Proveedor no encontrado.'; end if;
  update compras_solicitudes set proveedor_id = p_proveedor where id = v.id;
end $$;

-- ------------------------------------------------- 3. Bodega de controlistas (como la de soldadura)
create table if not exists bodega_controlistas (
  id               uuid primary key default gen_random_uuid(),
  fecha            date not null default ((now() at time zone 'America/Guayaquil')::date),
  tipo             text not null check (tipo in ('transferencia','consumo','devolucion')),
  articulo_id      uuid not null references articulos(id),
  cantidad         numeric(14,3) not null check (cantidad > 0),
  costo_unitario   numeric(14,4) not null default 0,
  vehiculo_id      uuid references vehiculos(id),
  orden_trabajo_id uuid references ordenes_trabajo(id),
  lugar            text,
  movimiento_id    uuid references movimientos_inventario(id),
  observacion      text,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (tipo <> 'consumo' or vehiculo_id is not null),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists bodega_controlistas_art on bodega_controlistas (articulo_id) where not anulado;
create index if not exists bodega_controlistas_veh on bodega_controlistas (vehiculo_id) where not anulado;
comment on table bodega_controlistas is 'Repuestos e insumos que llevan los controlistas para atender unidades fuera del taller: transferencia desde bodega principal (sale del kardex), uso en una unidad (y su OT si tiene) y devolución (vuelve al kardex).';
comment on column bodega_controlistas.lugar is 'Dónde se atendió la unidad (patio, ruta, cliente…).';

do $$ begin perform aplicar_reglas_comunes(); end $$;

create or replace function ve_bodega_controlistas() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('bodega') or es_jefe() or tiene_permiso('actas') $$;
grant execute on function ve_bodega_controlistas() to authenticated;
alter table bodega_controlistas enable row level security;
drop policy if exists leer on bodega_controlistas;
create policy leer on bodega_controlistas for select to authenticated using ((select ve_bodega_controlistas()));
grant select on bodega_controlistas to authenticated;
revoke insert, update, delete on bodega_controlistas from authenticated;

create or replace function _saldo_controlistas(p_art uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when tipo = 'transferencia' then cantidad else -cantidad end), 0) from bodega_controlistas where articulo_id = p_art and not anulado
$$;

create or replace function transferir_a_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_saldo numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not tiene_permiso('bodega') then raise exception 'La transferencia la hace bodega principal.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  select saldo into v_saldo from v_saldos_articulo where id = v_art;
  if coalesce(v_saldo, 0) < v_c then raise exception 'Saldo insuficiente en bodega principal: hay % y se quiere transferir %.', coalesce(v_saldo, 0), v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, 0, v_c, 'Transferencia a bodega de controlistas' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'transferencia', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', _saldo_controlistas(v_art), 'saldo_principal', v_saldo - v_c);
end $$;

-- Lo usado en una unidad. p: { articulo_id, cantidad, vehiculo_id, orden_trabajo_id?, lugar?, fecha?, observacion? }
create or replace function consumir_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_id uuid; v_veh uuid := nullif(p->>'vehiculo_id', '')::uuid;
        v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('actas') or es_jefe()) then raise exception 'Lo usado lo registran los controlistas o los jefes.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  if v_veh is null or not exists (select 1 from vehiculos where id = v_veh) then raise exception 'Elija la unidad que se atendió.'; end if;
  v_s := _saldo_controlistas(v_art);
  if v_s < v_c then raise exception 'Saldo insuficiente en la bodega de controlistas: hay % y se quiere usar %.', v_s, v_c; end if;
  -- Si la unidad tiene una OT abierta, el uso se carga también a esa OT
  if v_ot is null then select id into v_ot from ordenes_trabajo where vehiculo_id = v_veh and not anulado and estado <> 'entregado' order by fecha_apertura desc limit 1; end if;
  if v_ot is not null and not exists (select 1 from ordenes_trabajo where id = v_ot and vehiculo_id = v_veh and not anulado and estado <> 'entregado') then raise exception 'La OT no es de esa unidad o no está abierta.'; end if;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, vehiculo_id, orden_trabajo_id, lugar, observacion)
  values (v_fecha, 'consumo', v_art, v_c, _costo_kardex(v_art), v_veh, v_ot, nullif(trim(p->>'lugar'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', v_s - v_c, 'orden_trabajo_id', v_ot);
end $$;

create or replace function devolver_de_controlistas(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_art uuid := (p->>'articulo_id')::uuid; v_c numeric := _num(p->>'cantidad'); v_s numeric; v_mov uuid; v_id uuid;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not ve_bodega_controlistas() then raise exception 'No puede mover la bodega de controlistas.'; end if;
  if coalesce(v_c, 0) <= 0 then raise exception 'Escriba la cantidad.'; end if;
  v_s := _saldo_controlistas(v_art);
  if v_s < v_c then raise exception 'En la bodega de controlistas hay % y se quiere devolver %.', v_s, v_c; end if;
  perform set_config('taller.transferencia', 'si', true);
  insert into movimientos_inventario (fecha, articulo_id, entrada, salida, observacion, origen)
  values (v_fecha, v_art, v_c, 0, 'Devolución de bodega de controlistas' || coalesce(' · ' || nullif(trim(p->>'observacion'), ''), ''), 'transferencia') returning id into v_mov;
  insert into bodega_controlistas (fecha, tipo, articulo_id, cantidad, costo_unitario, movimiento_id, observacion)
  values (v_fecha, 'devolucion', v_art, v_c, _costo_kardex(v_art), v_mov, nullif(trim(p->>'observacion'), '')) returning id into v_id;
  return jsonb_build_object('id', v_id, 'saldo_controlistas', v_s - v_c);
end $$;

create or replace function anular_mov_controlistas(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare m bodega_controlistas;
begin
  select * into m from bodega_controlistas where id = p_id and not anulado for update;
  if m.id is null then raise exception 'Movimiento no encontrado.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  if m.tipo = 'transferencia' and not tiene_permiso('bodega') then raise exception 'La transferencia la anula bodega.'; end if;
  if m.tipo <> 'transferencia' and not ve_bodega_controlistas() then raise exception 'No puede anular este movimiento.'; end if;
  if m.tipo = 'transferencia' and _saldo_controlistas(m.articulo_id) < m.cantidad then
    raise exception 'Ya se usó parte de esa transferencia: el saldo de controlistas quedaría negativo.';
  end if;
  if m.movimiento_id is not null then
    perform set_config('taller.transferencia', 'si', true);
    update movimientos_inventario set anulado = true, anulado_motivo = 'Bodega de controlistas: ' || trim(p_motivo) where id = m.movimiento_id;
  end if;
  update bodega_controlistas set anulado = true, anulado_motivo = trim(p_motivo) where id = m.id;
end $$;

create or replace view v_bodega_controlistas as
select m.id, m.fecha, m.tipo, m.articulo_id, a.codigo, a.nombre as articulo, a.tipo as articulo_tipo, m.cantidad,
       case when (select tiene_permiso('ver_costos') or es_jefe()) then m.costo_unitario end as costo_unitario,
       m.vehiculo_id, ve.codigo as vehiculo, m.orden_trabajo_id, o.numero as ot_numero, m.lugar,
       m.observacion, m.anulado, m.anulado_motivo, m.creado_en, u.nombre_completo as registrado_por
  from bodega_controlistas m join articulos a on a.id = m.articulo_id
  left join vehiculos ve on ve.id = m.vehiculo_id left join ordenes_trabajo o on o.id = m.orden_trabajo_id left join usuarios u on u.id = m.creado_por
 where (select ve_bodega_controlistas());
create or replace view v_saldos_controlistas as
select a.id as articulo_id, a.codigo, a.nombre,
       sum(case when m.tipo = 'transferencia' then m.cantidad else 0 end) as transferido,
       sum(case when m.tipo = 'consumo' then m.cantidad else 0 end) as consumido,
       sum(case when m.tipo = 'devolucion' then m.cantidad else 0 end) as devuelto,
       sum(case when m.tipo = 'transferencia' then m.cantidad else -m.cantidad end) as saldo
  from bodega_controlistas m join articulos a on a.id = m.articulo_id
 where not m.anulado and (select ve_bodega_controlistas())
 group by a.id, a.codigo, a.nombre;
grant select on v_bodega_controlistas, v_saldos_controlistas to authenticated;

-- ------------------------------------------------- 4. Revisión (checklist y daños) que hace el técnico
alter table ordenes_trabajo add column if not exists revision_por uuid references usuarios(id);
alter table ordenes_trabajo add column if not exists revision_en timestamptz;
comment on column ordenes_trabajo.revision_por is 'Quién hizo (o completó) la revisión de la unidad: checklist y daños.';
-- p: { orden_trabajo_id, checklist: [{ item_checklist_id, resultado, observacion }], danos: [{ numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion }] }
create or replace function guardar_revision_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; x jsonb; n int := 0; d int := 0;
begin
  if not (rol_actual() in ('tecnico','lider_taller') or tiene_permiso('operar_ot')) then raise exception 'La revisión la hacen los técnicos y quien opera la OT.'; end if;
  select * into v_ot from ordenes_trabajo where id = nullif(p->>'orden_trabajo_id', '')::uuid and not anulado;
  if v_ot.id is null then raise exception 'OT no encontrada.'; end if;
  if v_ot.estado = 'entregado' then raise exception 'La OT % ya se entregó.', v_ot.numero; end if;
  if v_ot.vehiculo_id is null then raise exception 'Esta OT no tiene unidad.'; end if;
  for x in select * from jsonb_array_elements(coalesce(p->'checklist', '[]'::jsonb)) loop
    continue when coalesce(x->>'resultado', '') = '';
    if x->>'resultado' <> 'ok' and coalesce(trim(x->>'observacion'), '') = '' then
      raise exception 'Escriba una observación en “%”.', (select nombre from items_checklist where id = (x->>'item_checklist_id')::uuid);
    end if;
    insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
    values (v_ot.id, (x->>'item_checklist_id')::uuid, x->>'resultado', nullif(trim(x->>'observacion'), ''))
    on conflict (orden_trabajo_id, item_checklist_id) do update set resultado = excluded.resultado, observacion = excluded.observacion;
    n := n + 1;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p->'danos', '[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_ot.vehiculo_id, v_ot.id, (x->>'numero_marca')::int, x->>'vista', (x->>'posicion_x')::numeric, (x->>'posicion_y')::numeric, x->>'tipo_dano', nullif(trim(x->>'descripcion'), ''));
    d := d + 1;
  end loop;
  if n + d = 0 then raise exception 'Marque al menos un punto del checklist o un daño.'; end if;
  update ordenes_trabajo set revision_por = usuario_actual(), revision_en = now() where id = v_ot.id;
  return jsonb_build_object('checklist', n, 'danos', d);
end $$;

-- ------------------------------------------------- 5. Repuestos que pasan de una unidad a otra (canibalización)
create table if not exists piezas_entre_unidades (
  id                   uuid primary key default gen_random_uuid(),
  fecha                date not null default ((now() at time zone 'America/Guayaquil')::date),
  vehiculo_origen_id   uuid not null references vehiculos(id),
  vehiculo_destino_id  uuid not null references vehiculos(id),
  orden_trabajo_id     uuid references ordenes_trabajo(id),
  pieza                text not null,
  articulo_id          uuid references articulos(id),
  cantidad             numeric(10,2) not null default 1 check (cantidad > 0),
  motivo               text,
  tecnico_id           uuid references tecnicos(id),
  estado               text not null default 'por_reponer' check (estado in ('por_reponer','repuesta','no_se_repone')),
  repuesta_en          date,
  repuesta_como        text,
  observacion          text,
  anulado              boolean not null default false,
  anulado_motivo       text,
  anulado_por          uuid references usuarios(id),
  anulado_en           timestamptz,
  creado_en            timestamptz not null default now(),
  creado_por           uuid references usuarios(id),
  actualizado_en       timestamptz,
  actualizado_por      uuid references usuarios(id),
  check (vehiculo_origen_id <> vehiculo_destino_id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists piezas_entre_origen on piezas_entre_unidades (vehiculo_origen_id) where not anulado;
create index if not exists piezas_entre_destino on piezas_entre_unidades (vehiculo_destino_id) where not anulado;
comment on table piezas_entre_unidades is 'Piezas que se sacan de una unidad (normalmente parada) para reparar otra. Queda pendiente reponerla en la unidad de origen.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
create or replace function opera_piezas() returns boolean
language sql stable security definer set search_path = public as $$ select tiene_permiso('operar_ot') or tiene_permiso('bodega') or es_jefe() $$;
alter table piezas_entre_unidades enable row level security;
drop policy if exists leer on piezas_entre_unidades;
create policy leer on piezas_entre_unidades for select to authenticated using ((select rol_actual()) is not null and (select rol_actual()) not in ('proveedor','ventas'));
grant select on piezas_entre_unidades to authenticated;
revoke insert, update, delete on piezas_entre_unidades from authenticated;

-- p: { id?, fecha?, vehiculo_origen_id, vehiculo_destino_id, orden_trabajo_id?, pieza, articulo_id?, cantidad?, motivo?, tecnico_id?, observacion? }
create or replace function guardar_pieza_entre_unidades(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v piezas_entre_unidades; v_ot uuid := nullif(p->>'orden_trabajo_id', '')::uuid; v_dest uuid := nullif(p->>'vehiculo_destino_id', '')::uuid;
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if nullif(p->>'vehiculo_origen_id', '') is null or v_dest is null then raise exception 'Elija de qué unidad sale la pieza y a qué unidad va.'; end if;
  if p->>'vehiculo_origen_id' = p->>'vehiculo_destino_id' then raise exception 'La unidad de origen y la de destino deben ser distintas.'; end if;
  if coalesce(trim(p->>'pieza'), '') = '' then raise exception 'Escriba qué pieza se pasó.'; end if;
  if v_ot is null then select id into v_ot from ordenes_trabajo where vehiculo_id = v_dest and not anulado and estado <> 'entregado' order by fecha_apertura desc limit 1; end if;
  if nullif(p->>'id', '') is null then
    insert into piezas_entre_unidades (fecha, vehiculo_origen_id, vehiculo_destino_id, orden_trabajo_id, pieza, articulo_id, cantidad, motivo, tecnico_id, observacion)
    values (coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date), (p->>'vehiculo_origen_id')::uuid, v_dest, v_ot,
            upper(trim(p->>'pieza')), nullif(p->>'articulo_id', '')::uuid, coalesce(_num(p->>'cantidad'), 1), nullif(trim(p->>'motivo'), ''),
            nullif(p->>'tecnico_id', '')::uuid, nullif(trim(p->>'observacion'), ''))
    returning * into v;
  else
    select * into v from piezas_entre_unidades where id = (p->>'id')::uuid and not anulado for update;
    if v.id is null then raise exception 'Registro no encontrado.'; end if;
    update piezas_entre_unidades set fecha = coalesce(nullif(p->>'fecha', '')::date, fecha), vehiculo_origen_id = (p->>'vehiculo_origen_id')::uuid, vehiculo_destino_id = v_dest,
           orden_trabajo_id = v_ot, pieza = upper(trim(p->>'pieza')), articulo_id = nullif(p->>'articulo_id', '')::uuid, cantidad = coalesce(_num(p->>'cantidad'), cantidad),
           motivo = nullif(trim(p->>'motivo'), ''), tecnico_id = nullif(p->>'tecnico_id', '')::uuid, observacion = nullif(trim(p->>'observacion'), '')
     where id = v.id returning * into v;
  end if;
  return v.id;
end $$;

-- p_estado: repuesta | no_se_repone | por_reponer (reabrir)
create or replace function cerrar_pieza_entre_unidades(p_id uuid, p_estado text, p_como text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if p_estado not in ('repuesta','no_se_repone','por_reponer') then raise exception 'Estado no válido.'; end if;
  if p_estado <> 'por_reponer' and coalesce(trim(p_como), '') = '' then
    raise exception '%', case when p_estado = 'repuesta' then 'Escriba cómo se repuso (ej. compra SC-…, de bodega, de otra unidad).' else 'Escriba por qué no se repone.' end;
  end if;
  update piezas_entre_unidades set estado = p_estado, repuesta_en = case when p_estado = 'por_reponer' then null else (now() at time zone 'America/Guayaquil')::date end,
         repuesta_como = case when p_estado = 'por_reponer' then null else trim(p_como) end
   where id = p_id and not anulado;
  if not found then raise exception 'Registro no encontrado.'; end if;
end $$;

create or replace function anular_pieza_entre_unidades(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not opera_piezas() then raise exception 'Lo registran los jefes, quien opera las OT o bodega.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba el motivo.'; end if;
  update piezas_entre_unidades set anulado = true, anulado_motivo = trim(p_motivo) where id = p_id and not anulado;
  if not found then raise exception 'Registro no encontrado.'; end if;
end $$;

create or replace view v_piezas_entre_unidades as
select x.*, vo.codigo as origen, vo.estado as origen_estado, vd.codigo as destino, o.numero as ot_numero, a.codigo as articulo_codigo,
       t.codigo as tecnico_codigo, t.nombres as tecnico, u.nombre_completo as registrado_por,
       (now() at time zone 'America/Guayaquil')::date - x.fecha as dias
  from piezas_entre_unidades x join vehiculos vo on vo.id = x.vehiculo_origen_id join vehiculos vd on vd.id = x.vehiculo_destino_id
  left join ordenes_trabajo o on o.id = x.orden_trabajo_id left join articulos a on a.id = x.articulo_id
  left join tecnicos t on t.id = x.tecnico_id left join usuarios u on u.id = x.creado_por
 where (select rol_actual()) is not null and (select rol_actual()) not in ('proveedor','ventas');
grant select on v_piezas_entre_unidades to authenticated;

-- ------------------------------------------------- 6. Salidas masivas para el S3 del Syscompsa
-- Salidas de artículos CONTABLES sin S3, agrupadas como el formato del Syscompsa:
-- NO_PARTE · CENTRO DE CONSUMO · Sub-Centro · Cantidad
create or replace function salidas_syscompsa(p_desde date, p_hasta date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not tiene_permiso('bodega') then raise exception 'Las salidas para el Syscompsa las prepara bodega.'; end if;
  with m as (
    select mi.id, a.codigo as no_parte, a.nombre, mi.salida,
           upper(coalesce(nullif(trim(mi.movil), ''), ve.codigo, '')) as centro,
           upper(coalesce(nullif(trim(a.subcentro), ''), case when o.motivo_ingreso = 'preventivo' then 'PREVENTIVO' when o.id is not null then 'CORRECTIVO' end, 'CORRECTIVO')) as subcentro
      from movimientos_inventario mi join articulos a on a.id = mi.articulo_id
      left join ordenes_trabajo o on o.id = mi.orden_trabajo_id left join vehiculos ve on ve.id = mi.vehiculo_id
     where not mi.anulado and mi.salida > 0 and mi.ajuste is null and mi.ajuste_mes is null and a.tipo = 'CONTABLE'
       and coalesce(trim(mi.s3), '') = '' and mi.fecha between p_desde and p_hasta and coalesce(a.codigo, '') <> ''
  )
  select jsonb_build_object(
    'filas', coalesce((select jsonb_agg(x order by x.centro, x.no_parte) from (
        select no_parte, max(nombre) as nombre, centro, subcentro, sum(salida) as cantidad, count(*) as movimientos
          from m group by no_parte, centro, subcentro) x), '[]'::jsonb),
    'ids', coalesce((select jsonb_agg(id) from m), '[]'::jsonb),
    'movimientos', (select count(*) from m),
    'sin_centro', (select count(*) from m where centro = ''))
  into r;
  return r;
end $$;

-- Después de cargarlas en el Syscompsa: se les pone el número S3 a todas.
create or replace function marcar_s3_masivo(p_ids uuid[], p_s3 text) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('bodega') then raise exception 'El S3 lo pone bodega.'; end if;
  if coalesce(trim(p_s3), '') = '' then raise exception 'Escriba el número de S3 del Syscompsa.'; end if;
  update movimientos_inventario set s3 = trim(p_s3) where id = any(p_ids) and not anulado and coalesce(trim(s3), '') = '';
  get diagnostics n = row_count;
  return n;
end $$;

do $$
declare f text;
begin
  foreach f in array array['asignar_proveedor_solicitud(uuid,uuid)','transferir_a_controlistas(jsonb)','consumir_controlistas(jsonb)','devolver_de_controlistas(jsonb)',
                           'anular_mov_controlistas(uuid,text)','guardar_revision_ot(jsonb)','guardar_pieza_entre_unidades(jsonb)','cerrar_pieza_entre_unidades(uuid,text,text)',
                           'anular_pieza_entre_unidades(uuid,text)','salidas_syscompsa(date,date)','marcar_s3_masivo(uuid[],text)','opera_piezas()'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- Costo de la OT: suma también lo usado de la bodega de controlistas (a repuestos de mecánica)
create or replace view v_ot_costos as
select o.id as orden_trabajo_id,
       round(coalesce(r.mec, 0) + coalesce(bc.v, 0), 2) as repuestos_mecanica, round(coalesce(r.sol, 0) + coalesce(bs.v, 0), 2) as repuestos_soldadura,
       coalesce(te.mec, 0) as terceros_mecanica, coalesce(te.sol, 0) as terceros_soldadura,
       coalesce(mo.mec, 0) as mano_obra_mecanica, coalesce(mo.sol, 0) as mano_obra_soldadura,
       coalesce(mo.sin_tarifa, 0) as horas_sin_tarifa,
       round(coalesce(r.mec, 0) + coalesce(bc.v, 0) + coalesce(te.mec, 0) + coalesce(mo.mec, 0) + coalesce(fr.v, 0), 2) as total_mecanica,
       round(coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.sol, 0) + coalesce(mo.sol, 0), 2) as total_soldadura,
       round(coalesce(r.mec, 0) + coalesce(r.sol, 0) + coalesce(bs.v, 0) + coalesce(te.mec, 0) + coalesce(te.sol, 0) + coalesce(mo.mec, 0) + coalesce(mo.sol, 0) + coalesce(fr.v, 0) + coalesce(bc.v, 0), 2) as total,
       coalesce(fr.v, 0) as friccion
  from ordenes_trabajo o
  left join lateral (
    select round(sum(case when x.taller = 'mecanica' then x.v else 0 end), 2) as mec, round(sum(case when x.taller = 'soldadura' then x.v else 0 end), 2) as sol
      from (select rp.taller, (rp.cantidad - coalesce((select sum(d.cantidad) from ot_repuestos_devoluciones d where d.repuesto_id = rp.id and not d.anulado), 0))
                   * case when a.tipo = 'CONTABLE' then rp.costo_unitario else 0 end as v
              from ot_repuestos rp join articulos a on a.id = rp.articulo_id where rp.orden_trabajo_id = o.id and not rp.anulado) x) r on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_soldadura m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bs on true
  left join lateral (
    select round(sum(case when t.taller = 'mecanica' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as mec,
           round(sum(case when t.taller = 'soldadura' then coalesce(t.factura_valor, t.monto_aprobado, 0) else 0 end), 2) as sol
      from ot_terceros t where t.orden_trabajo_id = o.id and not t.anulado and t.estado <> 'cotizando') te on true
  left join lateral (
    select round(sum(case when tr.taller = 'mecanica' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as mec,
           round(sum(case when tr.taller = 'soldadura' then tt.horas * coalesce(tf.tarifa_hora, 0) else 0 end), 2) as sol,
           round(sum(case when tf.tarifa_hora is null then tt.horas else 0 end), 2) as sin_tarifa
      from ot_trabajos tr join ot_trabajo_tecnicos tt on tt.trabajo_id = tr.id and not tt.anulado
      left join lateral (select tarifa_hora from tarifas_tecnico x where x.tecnico_id = tt.tecnico_id and not x.anulado
                          and x.vigente_desde <= coalesce(tr.terminado_en, now())::date order by x.vigente_desde desc limit 1) tf on true
     where tr.orden_trabajo_id = o.id and not tr.anulado and tr.estado <> 'no_realizado') mo on true
  left join lateral (select round(sum(i.cantidad * i.costo_unitario), 2) as v from friccion_insumos i join friccion_ordenes f on f.id = i.orden_id
                      where f.orden_trabajo_id = o.id and not f.anulado and not i.anulado) fr on true
  left join lateral (select round(sum(m.cantidad * m.costo_unitario), 2) as v from bodega_controlistas m where m.orden_trabajo_id = o.id and m.tipo = 'consumo' and not m.anulado) bc on true
 where (select tiene_permiso('ver_costos'));

-- >>>>>>>>>>>>>>>>>>>> 034_factura_adjuntos.sql
-- =====================================================================
-- 034 · El proveedor adjunta el PDF (y el archivo XML) de su factura desde su portal.
-- Compras los abre o descarga al revisar la factura. (Después de 033.) Se puede correr más de una vez.
-- Los archivos se guardan en la base (tabla aparte, para no hacer lentas las consultas). Nada se borra:
-- al volver a subir, el adjunto anterior se anula con motivo.
-- =====================================================================

create table if not exists facturas_adjuntos (
  id               uuid primary key default gen_random_uuid(),
  invitacion_id    uuid not null references proveedor_invitaciones(id),
  tipo             text not null check (tipo in ('pdf','xml')),
  nombre           text not null,
  bytes            integer,
  contenido        text not null,
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists facturas_adjuntos_inv on facturas_adjuntos (invitacion_id) where not anulado;
comment on table facturas_adjuntos is 'PDF y XML de la factura que sube el proveedor en su portal. contenido = base64 (PDF) o el texto del XML. Se leen con ver_factura_adjunto().';
do $$ begin perform aplicar_reglas_comunes(); end $$;

-- La bitácora no copia el archivo (solo sus datos): se quita la columna "contenido" de lo que se registra.
create or replace function tg_auditoria() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_accion text;
begin
  if importando() then return null; end if;
  if tg_op = 'INSERT' then
    v_accion := 'crear';
  elsif to_jsonb(new) ? 'anulado' and (to_jsonb(new)->>'anulado')::boolean
        and not (to_jsonb(old)->>'anulado')::boolean then
    v_accion := 'anular';
  else
    v_accion := 'modificar';
  end if;
  insert into bitacora_auditoria (tabla, registro_id, accion, datos_antes, datos_despues, usuario_id)
  values (tg_table_name, (to_jsonb(new)->>'id')::uuid, v_accion,
          case when tg_op = 'UPDATE' then to_jsonb(old) - 'contenido' end, to_jsonb(new) - 'contenido', usuario_actual());
  return null;
end $$;

alter table facturas_adjuntos enable row level security;
revoke all on facturas_adjuntos from authenticated;   -- solo por funciones

create or replace function _guardar_adjunto_factura(p_inv uuid, p_tipo text, a jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_datos text := coalesce(a->>'datos', ''); v_bytes int;
begin
  if v_datos = '' then return; end if;
  v_bytes := coalesce(_num(a->>'bytes')::int, length(v_datos));
  if v_bytes > 3 * 1024 * 1024 then raise exception 'El archivo % pesa más de 3 MB.', upper(p_tipo); end if;
  if p_tipo = 'pdf' and left(v_datos, 5) <> 'JVBER' then raise exception 'El archivo no es un PDF.'; end if;
  update facturas_adjuntos set anulado = true, anulado_motivo = 'Reemplazado por un archivo nuevo', anulado_por = usuario_actual(), anulado_en = now()
   where invitacion_id = p_inv and tipo = p_tipo and not anulado;
  insert into facturas_adjuntos (invitacion_id, tipo, nombre, bytes, contenido)
  values (p_inv, p_tipo, left(coalesce(nullif(trim(a->>'nombre'), ''), 'factura.' || p_tipo), 120), v_bytes, v_datos);
end $$;
revoke all on function _guardar_adjunto_factura(uuid, text, jsonb) from public, authenticated;

-- El proveedor sube su factura. p: { numero, fecha, valor, xml, ruc, clave_acceso, pdf: {nombre, datos(base64), bytes}, xml_archivo: {nombre, datos(texto)} }
create or replace function portal_factura(p_invitacion uuid, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare i proveedor_invitaciones;
begin
  select * into i from proveedor_invitaciones where id = p_invitacion and proveedor_id = proveedor_actual() and not anulado;
  if i.id is null then raise exception 'Solicitud no encontrada.'; end if;
  if not _invitacion_adjudicada(i) then raise exception 'La factura se sube cuando el trabajo le fue adjudicado.'; end if;
  if i.factura_estado = 'aceptada' then raise exception 'La factura ya fue aceptada.'; end if;
  if coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'valor'), 0) <= 0 then raise exception 'Escriba el número y el valor de la factura (o cargue el XML).'; end if;
  if coalesce(p->'pdf'->>'datos', '') = '' and coalesce(nullif(p->>'xml', ''), p->'xml_archivo'->>'datos', '') = ''
     and not exists (select 1 from facturas_adjuntos where invitacion_id = i.id and not anulado) then
    raise exception 'Adjunte el PDF o el XML de la factura.';
  end if;
  update proveedor_invitaciones set factura_numero = trim(p->>'numero'), factura_fecha = nullif(p->>'fecha', '')::date, factura_valor = _num(p->>'valor'),
         factura_xml = coalesce(nullif(p->>'xml', ''), factura_xml), factura_ruc = nullif(trim(p->>'ruc'), ''), factura_clave_acceso = nullif(trim(p->>'clave_acceso'), ''),
         factura_estado = 'por_revisar', factura_comentario = null where id = i.id;
  perform _guardar_adjunto_factura(i.id, 'pdf', p->'pdf');
  perform _guardar_adjunto_factura(i.id, 'xml', coalesce(p->'xml_archivo', case when nullif(p->>'xml', '') is not null then jsonb_build_object('nombre', 'factura_' || trim(p->>'numero') || '.xml', 'datos', p->>'xml') end));
end $$;

-- Lista de adjuntos (sin el contenido). Para compras/jefes por invitación; el proveedor usa portal_mis_adjuntos().
create or replace function adjuntos_factura(p_invitaciones uuid[]) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'invitacion_id', a.invitacion_id, 'tipo', a.tipo, 'nombre', a.nombre, 'bytes', a.bytes, 'creado_en', a.creado_en) order by a.tipo), '[]')
    from facturas_adjuntos a
   where a.invitacion_id = any(p_invitaciones) and not a.anulado and (tiene_permiso('compras') or es_jefe())
$$;

create or replace function portal_mis_adjuntos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'invitacion_id', a.invitacion_id, 'tipo', a.tipo, 'nombre', a.nombre, 'bytes', a.bytes)), '[]')
    from facturas_adjuntos a join proveedor_invitaciones i on i.id = a.invitacion_id
   where i.proveedor_id = proveedor_actual() and proveedor_actual() is not null and not a.anulado
$$;

-- Contenido de un adjunto (para abrir o descargar).
create or replace function ver_factura_adjunto(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a facturas_adjuntos;
begin
  select f.* into a from facturas_adjuntos f join proveedor_invitaciones i on i.id = f.invitacion_id
   where f.id = p_id and not f.anulado and (tiene_permiso('compras') or es_jefe() or (i.proveedor_id = proveedor_actual() and proveedor_actual() is not null));
  if a.id is null then raise exception 'Archivo no encontrado.'; end if;
  return jsonb_build_object('nombre', a.nombre, 'tipo', a.tipo, 'datos', a.contenido);
end $$;
create or replace function portal_ver_adjunto(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$ select ver_factura_adjunto(p_id) $$;

do $$
declare f text;
begin
  foreach f in array array['portal_factura(uuid,jsonb)','adjuntos_factura(uuid[])','portal_mis_adjuntos()','ver_factura_adjunto(uuid)','portal_ver_adjunto(uuid)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 035_cartera_gestion.sql
-- =====================================================================
-- 035 · Cartera: "Pendiente de gestión" y "Por pagar".
-- Una factura solo pasa a POR PAGAR cuando tiene OC (de Alpwin) y, si la subió el proveedor, cuando compras ya la aceptó.
-- Las demás (sin OC o en revisión de compras) quedan en PENDIENTE DE GESTIÓN: se ven, pero no se programan ni se pagan.
-- Las facturas que suben los proveedores en su portal entran a la cartera apenas las suben (en gestión).
-- (Después de 034.) Se puede correr más de una vez. Nada se borra.
-- =====================================================================

alter table cartera_documentos add column if not exists oc_numero text;
alter table cartera_documentos add column if not exists invitacion_id uuid references proveedor_invitaciones(id);
comment on column cartera_documentos.oc_numero is 'OC de Alpwin. Sin OC la factura queda en pendiente de gestión.';
comment on column cartera_documentos.invitacion_id is 'Factura subida por el proveedor en su portal (adjuntos en facturas_adjuntos).';
alter table cartera_documentos drop constraint if exists cartera_documentos_estado_check;
alter table cartera_documentos add constraint cartera_documentos_estado_check check (estado in ('por_gestionar','pendiente','programada','pagada'));
comment on column cartera_documentos.estado is 'por_gestionar (sin OC o en revisión de compras) → pendiente (por pagar) → programada (en un plan de pagos) → pagada.';

-- ¿Qué falta para poder pagarla? null = nada (puede ir a por pagar).
create or replace function _falta_cartera(d cartera_documentos) returns text
language sql stable security definer set search_path = public as $$
  select case
    when d.invitacion_id is not null and exists (select 1 from proveedor_invitaciones i where i.id = d.invitacion_id and i.factura_estado = 'por_revisar') then 'revision'
    when d.origen = 'compra' and not exists (select 1 from compras_solicitudes s where s.id = d.origen_id and s.factura_numero is not null) then 'revision'
    when d.origen = 'tercero' and not exists (select 1 from ot_terceros t where t.id = d.origen_id and t.factura_numero is not null) then 'revision'
    when coalesce(trim(d.oc_numero), '') = '' then 'oc'
  end
$$;

-- Trae a la cartera las facturas de compras, terceros y las que suben los proveedores, y ordena por pagar / en gestión.
create or replace function sincronizar_cartera() returns integer
language plpgsql security definer set search_path = public as $$
declare n int; r record; d cartera_documentos;
begin
  if not tiene_permiso('cartera') then raise exception 'La cartera es para el maestro y el gerente.'; end if;
  select count(*) into n from cartera_documentos;
  -- 1. Facturas registradas en compras y en terceros de OT
  for r in select s.id, s.numero, s.tipo, s.factura_numero, s.factura_fecha, s.factura_valor, s.factura_xml, co.proveedor_id
             from compras_solicitudes s join compras_cotizaciones co on co.id = s.cotizacion_id
            where s.factura_numero is not null and s.factura_valor is not null and not s.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'compra' and c.origen_id = s.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'compra', r.id, r.numero, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml,
                                     case when r.tipo in ('servicio','reparacion') then 'servicios' end);
  end loop;
  for r in select t.id, o.numero || ' · línea ' || t.numero_linea as ref, t.factura_numero, t.factura_fecha, t.factura_valor, t.factura_xml, t.proveedor_id
             from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id
            where t.factura_numero is not null and t.factura_valor is not null and t.proveedor_id is not null and not t.anulado
              and not exists (select 1 from cartera_documentos c where c.origen = 'tercero' and c.origen_id = t.id and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, 'tercero', r.id, r.ref, r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml, 'servicios');
  end loop;
  -- 2. Facturas que el proveedor subió en su portal y compras todavía revisa
  for r in select i.id, i.proveedor_id, i.solicitud_id, i.tercero_id, i.factura_numero, i.factura_fecha, i.factura_valor, i.factura_xml,
                  coalesce((select s.numero from compras_solicitudes s where s.id = i.solicitud_id), (select o.numero || ' · línea ' || t.numero_linea from ot_terceros t join ordenes_trabajo o on o.id = t.orden_trabajo_id where t.id = i.tercero_id)) as ref,
                  (select s.tipo from compras_solicitudes s where s.id = i.solicitud_id) as tipo
             from proveedor_invitaciones i
            where i.factura_estado = 'por_revisar' and not i.anulado and i.factura_numero is not null and i.factura_valor is not null
              and not exists (select 1 from cartera_documentos c where c.origen = case when i.solicitud_id is not null then 'compra' else 'tercero' end
                                and c.origen_id = coalesce(i.solicitud_id, i.tercero_id) and not c.anulado) loop
    perform _nuevo_documento_cartera(r.proveedor_id, case when r.solicitud_id is not null then 'compra' else 'tercero' end, coalesce(r.solicitud_id, r.tercero_id), r.ref,
                                     r.factura_numero, coalesce(r.factura_fecha, current_date), r.factura_valor, r.factura_xml,
                                     case when r.tercero_id is not null or r.tipo in ('servicio','reparacion') then 'servicios' end);
    update cartera_documentos set invitacion_id = r.id where origen = case when r.solicitud_id is not null then 'compra' else 'tercero' end
       and origen_id = coalesce(r.solicitud_id, r.tercero_id) and not anulado;
  end loop;
  -- 3. Factura rechazada por compras: sale de la cartera (anulada, no borrada)
  update cartera_documentos c set anulado = true, anulado_motivo = 'Factura rechazada por compras: ' || coalesce(i.factura_comentario, '')
    from proveedor_invitaciones i
   where i.id = c.invitacion_id and i.factura_estado = 'rechazada' and not c.anulado and c.estado = 'por_gestionar';
  -- 4. Liga la invitación y trae la OC de su origen
  update cartera_documentos c set invitacion_id = i.id
    from proveedor_invitaciones i
   where c.invitacion_id is null and not c.anulado and i.factura_estado in ('por_revisar','aceptada') and not i.anulado
     and ((c.origen = 'compra' and i.solicitud_id = c.origen_id) or (c.origen = 'tercero' and i.tercero_id = c.origen_id));
  update cartera_documentos c set oc_numero = s.oc_numero from compras_solicitudes s
   where c.origen = 'compra' and s.id = c.origen_id and coalesce(trim(c.oc_numero), '') = '' and coalesce(trim(s.oc_numero), '') <> '' and not c.anulado;
  update cartera_documentos c set oc_numero = t.oc_numero from ot_terceros t
   where c.origen = 'tercero' and t.id = c.origen_id and coalesce(trim(c.oc_numero), '') = '' and coalesce(trim(t.oc_numero), '') <> '' and not c.anulado;
  -- 5. Por pagar o en gestión (lo programado o pagado no se toca)
  for d in select * from cartera_documentos where not anulado and estado in ('por_gestionar','pendiente') loop
    if _falta_cartera(d) is null and d.estado = 'por_gestionar' then
      -- al aceptarla, toma los datos definitivos registrados en compras o en la OT
      update cartera_documentos c set estado = 'pendiente',
             numero_factura = coalesce(x.numero, c.numero_factura), fecha_emision = coalesce(x.fecha, c.fecha_emision),
             vencimiento = coalesce(x.fecha, c.fecha_emision) + c.dias_credito
        from (select coalesce(s.factura_numero, t.factura_numero) numero, coalesce(s.factura_fecha, t.factura_fecha) fecha
                from (select 1) u left join compras_solicitudes s on d.origen = 'compra' and s.id = d.origen_id left join ot_terceros t on d.origen = 'tercero' and t.id = d.origen_id) x
       where c.id = d.id;
    elsif _falta_cartera(d) is not null and d.estado = 'pendiente' then
      update cartera_documentos set estado = 'por_gestionar' where id = d.id;
    end if;
  end loop;
  return (select count(*) from cartera_documentos) - n;
end $$;

-- Factura manual: con OC va directo a por pagar; sin OC, a pendiente de gestión.
create or replace function registrar_documento_cartera(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if nullif(p->>'proveedor_id', '') is null or coalesce(trim(p->>'numero'), '') = '' or coalesce(_num(p->>'total'), 0) <= 0 then raise exception 'Elija el proveedor y escriba el número y el total de la factura.'; end if;
  if exists (select 1 from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado) then raise exception 'Esa factura ya está en la cartera.'; end if;
  perform _nuevo_documento_cartera((p->>'proveedor_id')::uuid, 'manual', gen_random_uuid(), nullif(trim(p->>'referencia'), ''), trim(p->>'numero'),
          coalesce(nullif(p->>'fecha', '')::date, current_date), _num(p->>'total'), p->>'xml', nullif(p->>'concepto', ''));
  select id into v_id from cartera_documentos where proveedor_id = (p->>'proveedor_id')::uuid and numero_factura = trim(p->>'numero') and not anulado;
  update cartera_documentos set observacion = nullif(trim(p->>'observacion'), ''), oc_numero = nullif(trim(p->>'oc_numero'), ''),
         estado = case when coalesce(trim(p->>'oc_numero'), '') = '' then 'por_gestionar' else 'pendiente' end where id = v_id;
  return v_id;
end $$;

-- Poner la OC desde la cartera (también queda en la compra o en el tercero de la OT). Si ya no falta nada, pasa a por pagar.
create or replace function poner_oc_cartera(p_id uuid, p_oc text) returns text
language plpgsql security definer set search_path = public as $$
declare d cartera_documentos;
begin
  if not (tiene_permiso('cartera') or tiene_permiso('compras')) then raise exception 'La OC la ponen compras, el maestro o el gerente.'; end if;
  if coalesce(trim(p_oc), '') = '' then raise exception 'Escriba el número de OC de Alpwin.'; end if;
  select * into d from cartera_documentos where id = p_id and not anulado for update;
  if d.id is null then raise exception 'Factura no encontrada.'; end if;
  if d.estado in ('programada','pagada') then raise exception 'La factura ya está programada o pagada.'; end if;
  update cartera_documentos set oc_numero = trim(p_oc) where id = d.id returning * into d;
  if d.origen = 'compra' then update compras_solicitudes set oc_numero = trim(p_oc) where id = d.origen_id and coalesce(trim(oc_numero), '') = ''; end if;
  if d.origen = 'tercero' then update ot_terceros set oc_numero = trim(p_oc) where id = d.origen_id and coalesce(trim(oc_numero), '') = ''; end if;
  if _falta_cartera(d) is null then update cartera_documentos set estado = 'pendiente' where id = d.id; return 'pendiente'; end if;
  return 'por_gestionar';
end $$;

-- Programar y pagar: solo lo que está por pagar.
create or replace function programar_pagos(p_ids uuid[], p_fecha date) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_desde date := p_fecha - (extract(isodow from p_fecha)::int - 1); pl cartera_planes; n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if p_fecha is null then raise exception 'Elija la fecha de pago.'; end if;
  if exists (select 1 from cartera_documentos where id = any(p_ids) and estado = 'por_gestionar' and not anulado) then
    raise exception 'Hay facturas en pendiente de gestión (sin OC o en revisión de compras): no se pueden programar.';
  end if;
  select * into pl from cartera_planes where semana_desde = v_desde and not anulado;
  if pl.id is null then
    insert into cartera_planes (numero, semana_desde, semana_hasta) values (siguiente_numero('PP'), v_desde, v_desde + 6) returning * into pl;
  elsif pl.estado = 'aprobado' then
    update cartera_planes set estado = 'borrador', aprobado_por = null, aprobado_en = null where id = pl.id;
  end if;
  update cartera_documentos set estado = 'programada', fecha_programada = p_fecha, plan_id = pl.id where id = any(p_ids) and not anulado and estado = 'pendiente';
  get diagnostics n = row_count;
  update cartera_planes set total = (select coalesce(sum(valor_pagar), 0) from cartera_documentos where plan_id = pl.id and not anulado) where id = pl.id;
  return jsonb_build_object('plan', pl.numero, 'documentos', n);
end $$;
create or replace function registrar_pago_cartera(p_ids uuid[], p_fecha date, p_referencia text) returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if not tiene_permiso('cartera') then raise exception 'Solo maestro y gerente.'; end if;
  if coalesce(trim(p_referencia), '') = '' then raise exception 'Escriba la referencia del pago (transferencia, cheque…).'; end if;
  if exists (select 1 from cartera_documentos where id = any(p_ids) and estado = 'por_gestionar' and not anulado) then
    raise exception 'Hay facturas en pendiente de gestión (sin OC o en revisión de compras): no se pueden pagar.';
  end if;
  update cartera_documentos set estado = 'pagada', pago_fecha = coalesce(p_fecha, current_date), pago_referencia = trim(p_referencia)
   where id = any(p_ids) and not anulado and estado in ('pendiente','programada');
  get diagnostics n = row_count;
  return n;
end $$;

create or replace view v_cartera as
select d.id, d.proveedor_id, p.nombre as proveedor, p.ruc, p.tipo_contribuyente, d.origen, d.referencia, d.numero_factura, d.clave_acceso, d.fecha_emision,
       d.subtotal, d.iva, d.total, d.concepto, d.ret_renta_pct, d.ret_iva_pct, d.ret_renta, d.ret_iva, d.valor_pagar, d.dias_credito, d.vencimiento, d.criticidad,
       d.estado, d.fecha_programada, d.plan_id, pl.numero as plan_numero, pl.estado as plan_estado, d.pago_fecha, d.pago_referencia, d.observacion,
       d.vencimiento - (now() at time zone 'America/Guayaquil')::date as dias_para_vencer,
       case when d.estado = 'pagada' then 'pagada' when d.vencimiento < (now() at time zone 'America/Guayaquil')::date then 'vencida'
            when d.vencimiento <= (now() at time zone 'America/Guayaquil')::date + 7 then 'por_vencer' else 'al_dia' end as situacion,
       d.anulado, d.creado_en, d.oc_numero, d.invitacion_id, case when d.estado = 'por_gestionar' then _falta_cartera(d) end as falta
  from cartera_documentos d join proveedores p on p.id = d.proveedor_id left join cartera_planes pl on pl.id = d.plan_id
 where (select tiene_permiso('cartera'));
grant select on v_cartera to authenticated;

-- Tablero: lo por pagar ya no incluye lo que está en gestión; se muestra aparte.
create or replace function tablero_cartera() returns jsonb
language sql stable security definer set search_path = public as $$
  with d as (select * from cartera_documentos where not anulado and estado <> 'por_gestionar'), hoy as (select (now() at time zone 'America/Guayaquil')::date h),
       g as (select * from cartera_documentos where not anulado and estado = 'por_gestionar')
  select case when tiene_permiso('cartera') then jsonb_build_object(
    'por_pagar', (select coalesce(sum(valor_pagar), 0) from d where estado <> 'pagada'),
    'documentos', (select count(*) from d where estado <> 'pagada'),
    'por_gestionar', (select coalesce(sum(valor_pagar), 0) from g),
    'documentos_gestion', (select count(*) from g),
    'vencido', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento < h),
    'por_vencer_7', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado <> 'pagada' and vencimiento between h and h + 7),
    'programado', (select coalesce(sum(valor_pagar), 0) from d where estado = 'programada'),
    'pagado_mes', (select coalesce(sum(valor_pagar), 0) from d, hoy where estado = 'pagada' and date_trunc('month', pago_fecha) = date_trunc('month', h)),
    'retenciones_pendientes', (select coalesce(sum(ret_renta + ret_iva), 0) from d where estado <> 'pagada'),
    'dias_promedio_pago', (select round(avg(pago_fecha - fecha_emision), 1) from d where estado = 'pagada' and pago_fecha >= current_date - 180),
    'por_facturar', (select coalesce((pendiente_por_facturar(date_trunc('month', current_date)::date, current_date)->>'pendiente')::numeric, 0)),
    'antiguedad', (select jsonb_build_object(
        'al_dia', coalesce(sum(valor_pagar) filter (where vencimiento >= h), 0),
        '1_30', coalesce(sum(valor_pagar) filter (where h - vencimiento between 1 and 30), 0),
        '31_60', coalesce(sum(valor_pagar) filter (where h - vencimiento between 31 and 60), 0),
        '61_90', coalesce(sum(valor_pagar) filter (where h - vencimiento between 61 and 90), 0),
        'mas_90', coalesce(sum(valor_pagar) filter (where h - vencimiento > 90), 0)) from d, hoy where estado <> 'pagada'),
    'por_criticidad', (select coalesce(jsonb_object_agg(criticidad, v), '{}') from (select criticidad, sum(valor_pagar) v from d where estado <> 'pagada' group by 1) x),
    'por_proveedor', (select coalesce(jsonb_agg(x order by x.saldo desc), '[]') from (select p.nombre as proveedor, count(*) n, sum(d.valor_pagar) saldo,
        sum(d.valor_pagar) filter (where d.vencimiento < (select h from hoy)) vencido from d join proveedores p on p.id = d.proveedor_id where d.estado <> 'pagada' group by p.nombre) x)) end
$$;

-- Lo que ya está en la cartera: lo pendiente sin OC pasa a pendiente de gestión.
do $$
begin
  update cartera_documentos c set oc_numero = s.oc_numero from compras_solicitudes s
   where c.origen = 'compra' and s.id = c.origen_id and c.oc_numero is null and coalesce(trim(s.oc_numero), '') <> '';
  update cartera_documentos c set oc_numero = t.oc_numero from ot_terceros t
   where c.origen = 'tercero' and t.id = c.origen_id and c.oc_numero is null and coalesce(trim(t.oc_numero), '') <> '';
  update cartera_documentos set estado = 'por_gestionar' where estado = 'pendiente' and not anulado and coalesce(trim(oc_numero), '') = '';
end $$;

do $$
declare f text;
begin
  foreach f in array array['sincronizar_cartera()','registrar_documento_cartera(jsonb)','poner_oc_cartera(uuid,text)','programar_pagos(uuid[],date)','registrar_pago_cartera(uuid[],date,text)','tablero_cartera()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 036_portal_adjudicadas.sql
-- =====================================================================
-- 036 · Portal de proveedores: el proveedor ve (y puede facturar) TODO lo que se le adjudicó,
-- aunque compras haya registrado la cotización por su cuenta o no lo haya invitado por el portal.
-- Antes solo veía lo que cotizó desde el portal. (Después de 035.) Se puede correr más de una vez.
-- =====================================================================

-- Adjudicada = la cotización elegida es de ese proveedor (la haya cargado él o compras).
create or replace function _invitacion_adjudicada(i proveedor_invitaciones) returns boolean
language sql stable security definer set search_path = public as $$
  select case when i.solicitud_id is not null then exists (
                select 1 from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
                 where s.id = i.solicitud_id and c.proveedor_id = i.proveedor_id and not c.anulado
                   and s.estado not in ('solicitado','cotizando','por_aprobar') and not s.anulado)
              else exists (
                select 1 from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
                 where t.id = i.tercero_id and c.proveedor_id = i.proveedor_id and not c.anulado and t.estado <> 'cotizando' and not t.anulado) end
$$;

-- Crea en el portal lo adjudicado a este proveedor que todavía no tiene su ficha, y liga la cotización elegida.
create or replace function _asegurar_adjudicadas(p_prov uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare n int := 0; k int;
begin
  if p_prov is null then return 0; end if;
  insert into proveedor_invitaciones (proveedor_id, solicitud_id, cotizacion_compra_id, mensaje)
  select p_prov, s.id, s.cotizacion_id, 'Adjudicado por compras'
    from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
   where c.proveedor_id = p_prov and not c.anulado and not s.anulado and s.estado not in ('solicitado','cotizando','por_aprobar')
     and not exists (select 1 from proveedor_invitaciones i where i.proveedor_id = p_prov and i.solicitud_id = s.id and not i.anulado);
  get diagnostics k = row_count; n := n + k;
  insert into proveedor_invitaciones (proveedor_id, tercero_id, cotizacion_tercero_id, mensaje)
  select p_prov, t.id, t.cotizacion_id, 'Adjudicado por compras'
    from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
   where c.proveedor_id = p_prov and not c.anulado and not t.anulado and t.estado <> 'cotizando'
     and not exists (select 1 from proveedor_invitaciones i where i.proveedor_id = p_prov and i.tercero_id = t.id and not i.anulado);
  get diagnostics k = row_count; n := n + k;
  -- Invitado que no cotizó por el portal (compras cargó su precio): se liga la cotización elegida
  update proveedor_invitaciones i set cotizacion_compra_id = s.cotizacion_id
    from compras_solicitudes s join compras_cotizaciones c on c.id = s.cotizacion_id
   where i.proveedor_id = p_prov and i.solicitud_id = s.id and c.proveedor_id = p_prov and i.cotizacion_compra_id is distinct from s.cotizacion_id and not i.anulado;
  update proveedor_invitaciones i set cotizacion_tercero_id = t.cotizacion_id
    from ot_terceros t join ot_cotizaciones c on c.id = t.cotizacion_id
   where i.proveedor_id = p_prov and i.tercero_id = t.id and c.proveedor_id = p_prov and i.cotizacion_tercero_id is distinct from t.cotizacion_id and not i.anulado;
  return n;
end $$;
revoke all on function _asegurar_adjudicadas(uuid) from public, anon, authenticated;

-- La llama el portal al abrir (antes de portal_inicio).
create or replace function portal_actualizar() returns integer
language plpgsql security definer set search_path = public as $$
begin
  if proveedor_actual() is null then raise exception 'Su usuario no está vinculado a un proveedor.'; end if;
  return _asegurar_adjudicadas(proveedor_actual());
end $$;
revoke all on function portal_actualizar() from public, anon;
grant execute on function portal_actualizar() to authenticated;

-- Lo que ya está adjudicado hoy, para todos los proveedores
do $$ declare p uuid; begin
  for p in select id from proveedores loop perform _asegurar_adjudicadas(p); end loop;
end $$;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 037_compras_mejoras.sql
-- =====================================================================
-- 037 · Compras: elegir proveedor por línea (la solicitud se divide), devoluciones a proveedores,
-- cerrar lo que no va a llegar, y no tocar las líneas una vez que hay cotizaciones (salvo compras).
-- (Después de 036.) Se puede correr más de una vez. Nada se borra.
-- =====================================================================

alter table compras_solicitudes add column if not exists solicitud_origen_id uuid references compras_solicitudes(id);
comment on column compras_solicitudes.solicitud_origen_id is 'Si se dividió al elegir proveedores por línea: la solicitud de la que salió.';
alter table compras_lineas add column if not exists cantidad_cancelada numeric(14,3) not null default 0;
alter table compras_lineas add column if not exists cancelado_motivo text;
comment on column compras_lineas.cantidad_cancelada is 'Lo que el proveedor ya no va a entregar (se cerró lo pendiente con motivo).';

-- ------------------------------------------------- Devoluciones a proveedores
create table if not exists compras_devoluciones (
  id                  uuid primary key default gen_random_uuid(),
  solicitud_id        uuid not null references compras_solicitudes(id),
  linea_id            uuid not null references compras_lineas(id),
  fecha               date not null,
  cantidad            numeric(14,3) not null check (cantidad > 0),
  motivo              text not null,
  tipo                text not null check (tipo in ('reposicion','nota_credito')),
  documento           text,
  valor               numeric(12,2) not null default 0,
  movimiento_id       uuid references movimientos_inventario(id),
  nota_credito_numero text,
  nota_credito_fecha  date,
  anulado             boolean not null default false,
  anulado_motivo      text,
  anulado_por         uuid references usuarios(id),
  anulado_en          timestamptz,
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists compras_devoluciones_sol on compras_devoluciones (solicitud_id) where not anulado;
comment on table compras_devoluciones is 'Lo que se devuelve al proveedor (fallado, equivocado, sobrante…). reposicion = el proveedor lo vuelve a entregar (la línea queda pendiente otra vez); nota_credito = se descuenta del pago con la nota de crédito del proveedor. Si había entrado al kardex, sale del kardex.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table compras_devoluciones enable row level security;
drop policy if exists leer on compras_devoluciones;
create policy leer on compras_devoluciones for select to authenticated using ((select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega')));
grant select on compras_devoluciones to authenticated;
revoke insert, update, delete on compras_devoluciones from authenticated;

-- Recibido neto por línea = recibido − devuelto. Pendiente = pedido − cancelado − recibido neto.
create or replace function _recibido_linea(p_linea uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(ri.cantidad) from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = p_linea), 0)
       - coalesce((select sum(d.cantidad) from compras_devoluciones d where d.linea_id = p_linea and not d.anulado), 0)
$$;
create or replace function _pendiente_linea(p_linea uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select greatest(l.cantidad - l.cantidad_cancelada - _recibido_linea(l.id)
                  - coalesce((select sum(d.cantidad) from compras_devoluciones d where d.linea_id = l.id and not d.anulado and d.tipo = 'nota_credito'), 0), 0)
    from compras_lineas l where l.id = p_linea
$$;

create or replace function _estado_recepcion(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_pend numeric; v_rec numeric;
begin
  select coalesce(sum(_pendiente_linea(l.id)), 0),
         coalesce((select sum(ri.cantidad) from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado join compras_lineas x on x.id = ri.linea_id where x.solicitud_id = p_id), 0)
    into v_pend, v_rec
    from compras_lineas l where l.solicitud_id = p_id and not l.anulado;
  update compras_solicitudes set estado = case
      when v_rec = 0 and v_pend > 0 then estado   -- aún no llega nada: queda aprobado u ordenado
      when v_pend > 0 then 'recibido_parcial'
      when factura_numero is not null then 'facturado' else 'recibido' end
   where id = p_id and estado in ('aprobado','ordenado','recibido_parcial','recibido','facturado');
end $$;

-- Recepción: lo que se puede recibir es lo pendiente (incluye lo devuelto para reposición).
create or replace function recibir_compra(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; v_rec uuid; x jsonb; l compras_lineas; v_pend numeric; v_mov uuid; v_prov text; v_precio numeric; n int := 0; nk int := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date);
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La recepción la registra bodega o compras.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no está aprobada o ya se recibió completa.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha de recepción no puede ser futura.'; end if;
  select pr.nombre into v_prov from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  insert into compras_recepciones (solicitud_id, fecha, documento, e2, observacion)
  values (v.id, v_fecha, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''), nullif(trim(p->>'observacion'), '')) returning id into v_rec;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_pend := _pendiente_linea(l.id);
    if _num(x->>'cantidad') > v_pend then raise exception 'De “%” faltan recibir % y está recibiendo %.', l.descripcion, v_pend, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, e2, observacion, origen, vehiculo_id)
      values (v_fecha, l.articulo_id, _num(x->>'cantidad'), 0, v_prov, nullif(trim(p->>'documento'), ''), nullif(trim(p->>'e2'), ''),
              case when v.tipo = 'reparacion' then 'Reparación ' else 'Compra ' end || v.numero || coalesce(' · OC ' || v.oc_numero, ''), 'compra', null)
      returning id into v_mov;
      nk := nk + 1;
      if coalesce((p->>'actualizar_costo')::boolean, false) and tiene_permiso('ver_costos') then
        select precio_unitario into v_precio from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id;
        if v_precio is not null then
          insert into articulos_costos (articulo_id, costo) values (l.articulo_id, v_precio)
          on conflict (articulo_id) do update set costo = excluded.costo;
        end if;
      end if;
    end if;
    insert into compras_recepcion_items (recepcion_id, linea_id, cantidad, movimiento_id) values (v_rec, l.id, _num(x->>'cantidad'), v_mov);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad recibida de al menos una línea.'; end if;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('id', v_rec, 'lineas', n, 'entradas_kardex', nk, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace view v_compras_lineas as
select l.id, l.solicitud_id, l.numero_linea, l.articulo_id, a.codigo as articulo_codigo, l.descripcion, l.cantidad, l.unidad, l.observacion,
       coalesce(r.q, 0) as recibido, _pendiente_linea(l.id) as pendiente,
       l.cantidad_cancelada as cancelado, l.cancelado_motivo, coalesce(dv.q, 0) as devuelto
  from compras_lineas l left join articulos a on a.id = l.articulo_id
  left join (select ri.linea_id, sum(ri.cantidad) q from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado group by 1) r on r.linea_id = l.id
  left join (select linea_id, sum(cantidad) q from compras_devoluciones where not anulado group by 1) dv on dv.linea_id = l.id
 where not l.anulado and (select tiene_permiso('compras') or es_jefe() or tiene_permiso('bodega'));
grant select on v_compras_lineas to authenticated;

-- Cerrar lo que no va a llegar (el proveedor no tiene el resto). Baja también lo aprobado.
create or replace function cerrar_pendiente_compra(p_id uuid, p_motivo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; l compras_lineas; v_p numeric; v_valor numeric := 0; v_iva numeric; n int := 0;
begin
  if not tiene_permiso('compras') then raise exception 'Lo pendiente lo cierra compras.'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 3 then raise exception 'Escriba por qué no va a llegar lo pendiente.'; end if;
  v := _compra(p_id);
  if v.estado not in ('aprobado','ordenado','recibido_parcial') then raise exception 'La compra no tiene nada pendiente por recibir.'; end if;
  select iva_pct into v_iva from compras_cotizaciones where id = v.cotizacion_id;
  for l in select * from compras_lineas where solicitud_id = v.id and not anulado loop
    v_p := _pendiente_linea(l.id);
    continue when v_p <= 0;
    update compras_lineas set cantidad_cancelada = cantidad_cancelada + v_p,
           cancelado_motivo = trim(p_motivo) where id = l.id;
    v_valor := v_valor + coalesce((select precio_unitario from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id), 0) * v_p;
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'No hay nada pendiente por recibir.'; end if;
  if not exists (select 1 from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado join compras_lineas x on x.id = ri.linea_id where x.solicitud_id = v.id) then
    raise exception 'No ha llegado nada de esta compra: en lugar de cerrar lo pendiente, anule la solicitud.';
  end if;
  update compras_solicitudes set monto_aprobado = greatest(round(coalesce(monto_aprobado, 0) - v_valor * (1 + coalesce(v_iva, 0) / 100), 2), 0) where id = v.id;
  perform _estado_recepcion(v.id);
  return jsonb_build_object('lineas', n, 'valor', round(v_valor * (1 + coalesce(v_iva, 0) / 100), 2), 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

-- Devolver al proveedor. p: { solicitud_id, fecha, documento, tipo (reposicion|nota_credito), motivo, items: [{linea_id, cantidad}] }
create or replace function devolver_a_proveedor(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; x jsonb; l compras_lineas; v_neto numeric; v_mov uuid; v_prov text; v_precio numeric; v_iva numeric; n int := 0; v_total numeric := 0;
        v_fecha date := coalesce(nullif(p->>'fecha', '')::date, (now() at time zone 'America/Guayaquil')::date); v_tipo text := coalesce(nullif(p->>'tipo', ''), 'reposicion');
begin
  if not (tiene_permiso('compras') or tiene_permiso('bodega')) then raise exception 'La devolución la registra bodega o compras.'; end if;
  if v_tipo not in ('reposicion','nota_credito') then raise exception 'Elija si el proveedor lo repone o da nota de crédito.'; end if;
  if coalesce(length(trim(p->>'motivo')), 0) < 3 then raise exception 'Escriba por qué se devuelve.'; end if;
  if v_fecha > (now() at time zone 'America/Guayaquil')::date then raise exception 'La fecha no puede ser futura.'; end if;
  v := _compra((p->>'solicitud_id')::uuid);
  if v.estado not in ('recibido_parcial','recibido','facturado') then raise exception 'Solo se devuelve lo que ya se recibió.'; end if;
  select pr.nombre, c.iva_pct into v_prov, v_iva from compras_cotizaciones c join proveedores pr on pr.id = c.proveedor_id where c.id = v.cotizacion_id;
  perform set_config('taller.compra', 'si', true);
  for x in select * from jsonb_array_elements(coalesce(p->'items', '[]'::jsonb)) loop
    continue when coalesce(_num(x->>'cantidad'), 0) <= 0;
    select * into l from compras_lineas where id = (x->>'linea_id')::uuid and solicitud_id = v.id and not anulado;
    if l.id is null then raise exception 'Línea no válida.'; end if;
    v_neto := _recibido_linea(l.id);
    if _num(x->>'cantidad') > v_neto then raise exception 'De “%” se recibieron % (ya descontado lo devuelto) y quiere devolver %.', l.descripcion, v_neto, _num(x->>'cantidad'); end if;
    v_mov := null;
    if l.articulo_id is not null and exists (select 1 from compras_recepcion_items ri join compras_recepciones rc on rc.id = ri.recepcion_id and not rc.anulado where ri.linea_id = l.id and ri.movimiento_id is not null) then
      insert into movimientos_inventario (fecha, articulo_id, entrada, salida, proveedor, factura, observacion, origen)
      values (v_fecha, l.articulo_id, 0, _num(x->>'cantidad'), v_prov, nullif(trim(p->>'documento'), ''),
              'Devolución a proveedor ' || v.numero || ': ' || trim(p->>'motivo'), 'compra')
      returning id into v_mov;
    end if;
    v_precio := coalesce((select precio_unitario from compras_cotizacion_items where cotizacion_id = v.cotizacion_id and linea_id = l.id), 0);
    insert into compras_devoluciones (solicitud_id, linea_id, fecha, cantidad, motivo, tipo, documento, valor, movimiento_id)
    values (v.id, l.id, v_fecha, _num(x->>'cantidad'), trim(p->>'motivo'), v_tipo, nullif(trim(p->>'documento'), ''),
            round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2), v_mov);
    v_total := v_total + round(v_precio * _num(x->>'cantidad') * (1 + coalesce(v_iva, 0) / 100), 2);
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'Ponga la cantidad que se devuelve de al menos una línea.'; end if;
  if v_tipo = 'nota_credito' then
    update compras_solicitudes set monto_aprobado = greatest(coalesce(monto_aprobado, 0) - v_total, 0) where id = v.id;
  end if;
  -- Si el proveedor lo repone, la compra vuelve a quedar con algo por recibir.
  if v_tipo = 'reposicion' and v.estado in ('recibido','facturado') then
    update compras_solicitudes set estado = 'recibido_parcial' where id = v.id;
  else
    perform _estado_recepcion(v.id);
  end if;
  return jsonb_build_object('lineas', n, 'valor', v_total, 'estado', (select estado from compras_solicitudes where id = v.id));
end $$;

create or replace function nota_credito_devolucion(p_id uuid, p_numero text, p_fecha date) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not tiene_permiso('compras') then raise exception 'La nota de crédito la registra compras.'; end if;
  if coalesce(trim(p_numero), '') = '' then raise exception 'Escriba el número de la nota de crédito.'; end if;
  update compras_devoluciones set nota_credito_numero = trim(p_numero), nota_credito_fecha = coalesce(p_fecha, current_date)
   where id = p_id and tipo = 'nota_credito' and not anulado;
  if not found then raise exception 'Devolución no encontrada (o el proveedor la repone, sin nota de crédito).'; end if;
end $$;

-- ------------------------------------------------- Elegir proveedor por línea (la solicitud se divide)
-- p_asignacion: [{linea_id, cotizacion_id}]. Cada proveedor queda con su propia solicitud (su OC, recepción, factura y pago).
create or replace function adjudicar_por_linea(p_solicitud uuid, p_asignacion jsonb, p_comentario text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v compras_solicitudes; c compras_cotizaciones; v_lim numeric := parametro_num('limite_aprobacion_compras', 500);
        v_cots uuid[]; v_cot uuid; v_principal uuid; v_nueva compras_solicitudes; v_nc uuid; l compras_lineas; v_nl uuid; v_total numeric := 0;
        v_estado text; r jsonb := '[]'; v_sol uuid;
begin
  if not (tiene_permiso('compras') or es_maestro()) then raise exception 'Solo compras o el maestro eligen las cotizaciones.'; end if;
  v := _compra(p_solicitud);
  if v.estado not in ('solicitado','cotizando','por_aprobar') then raise exception 'La solicitud ya fue aprobada.'; end if;
  -- cada línea activa con una cotización que tenga su precio
  if exists (select 1 from compras_lineas q where q.solicitud_id = v.id and not q.anulado
              and not exists (select 1 from jsonb_array_elements(p_asignacion) a where (a->>'linea_id')::uuid = q.id)) then
    raise exception 'Elija el proveedor de todas las líneas.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_asignacion) a
              where not exists (select 1 from compras_cotizacion_items i join compras_cotizaciones cc on cc.id = i.cotizacion_id and not cc.anulado and cc.solicitud_id = v.id
                                 where i.cotizacion_id = (a->>'cotizacion_id')::uuid and i.linea_id = (a->>'linea_id')::uuid)) then
    raise exception 'Hay una línea asignada a un proveedor que no le puso precio.';
  end if;
  select array_agg(distinct (a->>'cotizacion_id')::uuid) into v_cots from jsonb_array_elements(p_asignacion) a;
  if array_length(v_cots, 1) = 1 then
    -- un solo proveedor: es la elección normal
    return elegir_cotizacion_compra(v_cots[1], p_comentario);
  end if;
  perform set_config('taller.dividir', 'si', true);
  -- se queda en esta solicitud el proveedor con más líneas
  select (a->>'cotizacion_id')::uuid into v_principal from jsonb_array_elements(p_asignacion) a group by 1 order by count(*) desc, 1 limit 1;
  foreach v_cot in array v_cots loop
    continue when v_cot = v_principal;
    select * into c from compras_cotizaciones where id = v_cot;
    insert into compras_solicitudes (numero, origen, orden_trabajo_id, vehiculo_id, taller, tipo, prioridad, justificacion, solicitud_origen_id, estado)
    values (siguiente_numero('SC'), v.origen, v.orden_trabajo_id, v.vehiculo_id, v.taller, v.tipo, v.prioridad,
            coalesce(v.justificacion, '') || ' (dividida de ' || v.numero || ')', v.id, 'cotizando')
    returning * into v_nueva;
    insert into compras_cotizaciones (solicitud_id, proveedor_id, fecha, referencia, plazo_entrega_dias, validez_dias, iva_pct, observacion)
    values (v_nueva.id, c.proveedor_id, c.fecha, c.referencia, c.plazo_entrega_dias, c.validez_dias, c.iva_pct, c.observacion) returning id into v_nc;
    for l in select cl.* from compras_lineas cl join jsonb_array_elements(p_asignacion) a on (a->>'linea_id')::uuid = cl.id
              where (a->>'cotizacion_id')::uuid = v_cot order by cl.numero_linea loop
      insert into compras_lineas (solicitud_id, numero_linea, articulo_id, descripcion, cantidad, unidad, observacion)
      values (v_nueva.id, coalesce((select max(numero_linea) from compras_lineas where solicitud_id = v_nueva.id), 0) + 1, l.articulo_id, l.descripcion, l.cantidad, l.unidad, l.observacion)
      returning id into v_nl;
      insert into compras_cotizacion_items (cotizacion_id, linea_id, precio_unitario)
      select v_nc, v_nl, precio_unitario from compras_cotizacion_items where cotizacion_id = v_cot and linea_id = l.id;
      update compras_lineas set anulado = true, anulado_motivo = 'Pasó a ' || v_nueva.numero || ' (otro proveedor)' where id = l.id;
    end loop;
    update compras_cotizaciones set subtotal = (select coalesce(sum(round(i.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items i join compras_lineas cl on cl.id = i.linea_id and not cl.anulado where i.cotizacion_id = v_nc)
     where id = v_nc;
    -- si el proveedor estaba invitado por el portal, su invitación pasa a la nueva solicitud
    update proveedor_invitaciones set solicitud_id = v_nueva.id, cotizacion_compra_id = v_nc
     where solicitud_id = v.id and proveedor_id = c.proveedor_id and not anulado;
  end loop;
  -- recalcula los totales de las cotizaciones que quedaron en esta solicitud
  update compras_cotizaciones cc set subtotal = (select coalesce(sum(round(i.precio_unitario * cl.cantidad, 2)), 0) from compras_cotizacion_items i join compras_lineas cl on cl.id = i.linea_id and not cl.anulado where i.cotizacion_id = cc.id)
   where cc.solicitud_id = v.id and not cc.anulado;
  -- aprobación con el TOTAL de todo lo adjudicado (no se parte para esquivar el límite)
  select coalesce(sum(cc.total), 0) into v_total from compras_cotizaciones cc
   where cc.id = v_principal or cc.solicitud_id in (select id from compras_solicitudes where solicitud_origen_id = v.id and not anulado);
  v_estado := case when es_maestro() or v_total <= v_lim then 'aprobado' else 'por_aprobar' end;
  for v_sol, v_cot in select v.id, v_principal union all
                      select s.id, cc.id from compras_solicitudes s join compras_cotizaciones cc on cc.solicitud_id = s.id and not cc.anulado
                       where s.solicitud_origen_id = v.id and not s.anulado and s.estado = 'cotizando' loop
    update compras_solicitudes set estado = v_estado, cotizacion_id = v_cot, propuesto_por = usuario_actual(), propuesto_en = now(),
           comentario_aprobacion = nullif(trim(p_comentario), ''),
           monto_aprobado = case when v_estado = 'aprobado' then (select total from compras_cotizaciones where id = v_cot) end,
           aprobado_por = case when v_estado = 'aprobado' then usuario_actual() end, aprobado_en = case when v_estado = 'aprobado' then now() end,
           aprobado_nivel = case when v_estado = 'aprobado' then case when v_total <= v_lim and tiene_permiso('compras') then 'compras' else 'maestro' end end
     where id = v_sol;
    r := r || jsonb_build_object('numero', (select numero from compras_solicitudes where id = v_sol), 'proveedor', (select pr.nombre from compras_cotizaciones x join proveedores pr on pr.id = x.proveedor_id where x.id = v_cot),
                                 'total', (select total from compras_cotizaciones where id = v_cot));
  end loop;
  return jsonb_build_object('estado', v_estado, 'total', v_total, 'limite', v_lim, 'solicitudes', r);
end $$;

-- ------------------------------------------------- Las líneas no se cambian una vez que hay cotizaciones (salvo compras)
create or replace function tg_lineas_con_cotizacion() returns trigger
language plpgsql as $$
declare v_estado text;
begin
  if usuario_actual() is null or importando() or _permitido('dividir') then return new; end if;  -- solo para usuarios del sistema
  select estado into v_estado from compras_solicitudes where id = new.solicitud_id;
  if v_estado not in ('solicitado','cotizando') and (tg_op = 'INSERT' or (old.cantidad, old.articulo_id, old.descripcion, old.anulado) is distinct from (new.cantidad, new.articulo_id, new.descripcion, new.anulado)) then
    raise exception 'La solicitud ya está %: no se agregan ni se cambian líneas. Pida otra compra.', replace(v_estado, '_', ' ');
  end if;
  if v_estado = 'cotizando' and not tiene_permiso('compras') and not es_maestro()
     and exists (select 1 from compras_cotizaciones where solicitud_id = new.solicitud_id and not anulado) then
    raise exception 'Compras ya tiene cotizaciones de esta solicitud: no se agregan ni se cambian líneas. Pida otra compra o hable con compras.';
  end if;
  return new;
end $$;
drop trigger if exists t5_lineas_con_cotizacion on compras_lineas;
create trigger t5_lineas_con_cotizacion before insert or update on compras_lineas for each row execute function tg_lineas_con_cotizacion();

do $$
declare f text;
begin
  foreach f in array array['cerrar_pendiente_compra(uuid,text)','devolver_a_proveedor(jsonb)','nota_credito_devolucion(uuid,text,date)','adjudicar_por_linea(uuid,jsonb,text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 038_ventas_editar_maestro.sql
-- =====================================================================
-- 038 · Ventas: el MAESTRO puede editar una cotización ya enviada, aceptada, rechazada o facturada
-- (no la finalizada). Exige motivo; la cotización conserva su estado y queda un historial de cada edición
-- (quién, cuándo, por qué, total antes y después). Las líneas anteriores se anulan, no se borran.
-- (Después de 037.) Se puede correr más de una vez.
-- =====================================================================

create table if not exists ventas_cotizacion_ediciones (
  id               uuid primary key default gen_random_uuid(),
  cotizacion_id    uuid not null references ventas_cotizaciones(id),
  estado           text not null,
  motivo           text not null,
  total_antes      numeric(12,2),
  total_despues    numeric(12,2),
  anulado          boolean not null default false,
  anulado_motivo   text,
  anulado_por      uuid references usuarios(id),
  anulado_en       timestamptz,
  creado_en        timestamptz not null default now(),
  creado_por       uuid references usuarios(id),
  actualizado_en   timestamptz,
  actualizado_por  uuid references usuarios(id),
  check (not anulado or coalesce(length(trim(anulado_motivo)),0) > 0)
);
create index if not exists ventas_ediciones_cot on ventas_cotizacion_ediciones (cotizacion_id);
comment on table ventas_cotizacion_ediciones is 'Historial de ediciones que hizo el maestro a cotizaciones de venta ya enviadas o aceptadas.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table ventas_cotizacion_ediciones enable row level security;
drop policy if exists leer on ventas_cotizacion_ediciones;
create policy leer on ventas_cotizacion_ediciones for select to authenticated using ((select ve_ventas()));
grant select on ventas_cotizacion_ediciones to authenticated;
revoke insert, update, delete on ventas_cotizacion_ediciones from authenticated;

create or replace function guardar_cotizacion_venta(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c ventas_cotizaciones; x jsonb; i int := 0; v_l lineas_venta; v_costo numeric; v_lista numeric; v_min numeric; v_desc numeric; v_pu numeric; v_desc_txt text;
        v_horas numeric; v_cant numeric; v_art articulos; v_inv record; v_inv_id uuid; v_hay_desc boolean := false; v_iva numeric := parametro_num('venta_iva_pct', 15);
        v_tar ventas_tarifas; v_mo numeric; v_mm numeric; v_edicion boolean := false; v_antes numeric;
begin
  if not tiene_permiso('ventas') then raise exception 'Las cotizaciones las hace Ventas (o el maestro / gerente).'; end if;
  if nullif(p->>'id', '') is not null then
    select * into c from ventas_cotizaciones where id = (p->>'id')::uuid and not anulado for update;
    if c.id is null then raise exception 'Cotización no encontrada.'; end if;
    if c.estado not in ('borrador','por_aprobar') then
      -- Ya enviada o aceptada: solo el maestro la edita, con motivo, y queda en el historial
      if c.estado = 'finalizada' then raise exception 'La venta ya está finalizada con su guía del Syscompsa: no se edita.'; end if;
      if not es_maestro() then raise exception 'La cotización ya fue enviada: solo el maestro puede editarla.'; end if;
      if coalesce(length(trim(p->>'motivo_edicion')), 0) < 3 then raise exception 'Escriba por qué se edita una cotización ya %.', c.estado; end if;
      v_edicion := true; v_antes := c.total;
    end if;
    update ventas_cotizaciones set cliente_id = (p->>'cliente_id')::uuid, vehiculo_id = nullif(p->>'vehiculo_id', '')::uuid, vehiculo_texto = nullif(trim(p->>'vehiculo_texto'), ''),
           contacto = nullif(trim(p->>'contacto'), ''), condiciones = nullif(trim(p->>'condiciones'), ''), observacion = nullif(trim(p->>'observacion'), ''),
           estado = case when v_edicion then estado else 'borrador' end,
           aprobado_por = case when v_edicion then aprobado_por end, aprobado_en = case when v_edicion then aprobado_en end
     where id = c.id returning * into c;
    -- Nada se borra: las líneas anteriores se anulan y se vuelven a escribir
    update ventas_cotizacion_lineas set anulado = true, anulado_motivo = 'Reemplazada al editar la cotización' where cotizacion_id = c.id and not anulado;
  else
    if nullif(p->>'cliente_id', '') is null then raise exception 'Elija el cliente.'; end if;
    insert into ventas_cotizaciones (numero, cliente_id, vehiculo_id, vehiculo_texto, contacto, condiciones, observacion, validez_hasta, iva_pct, vendedor_id)
    values (siguiente_numero('CV'), (p->>'cliente_id')::uuid, nullif(p->>'vehiculo_id', '')::uuid, nullif(trim(p->>'vehiculo_texto'), ''), nullif(trim(p->>'contacto'), ''),
            nullif(trim(p->>'condiciones'), ''), nullif(trim(p->>'observacion'), ''),
            (now() at time zone 'America/Guayaquil')::date + parametro_num('venta_validez_dias', 15)::int, v_iva, usuario_actual())
    returning * into c;
  end if;
  -- La tarifa sale del tipo de cliente
  select * into v_tar from ventas_tarifas where id = _tarifa_cliente(c.cliente_id);
  update ventas_cotizaciones set tarifa_id = v_tar.id where id = c.id;
  if jsonb_array_length(coalesce(p->'lineas', '[]')) = 0 then raise exception 'Agregue al menos una línea.'; end if;
  for x in select * from jsonb_array_elements(p->'lineas') loop
    i := i + 1;
    v_cant := _num(x->>'cantidad'); v_desc := coalesce(_num(x->>'descuento_pct'), 0); v_horas := null; v_art := null; v_inv_id := null;
    if coalesce(v_cant, 0) <= 0 then raise exception 'Línea %: escriba la cantidad.', i; end if;
    if v_desc < 0 or v_desc >= 100 then raise exception 'Línea %: descuento no válido.', i; end if;
    if x->>'tipo' = 'articulo' then
      select * into v_art from articulos where id = (x->>'articulo_id')::uuid;
      if v_art.id is null then raise exception 'Línea %: artículo no encontrado.', i; end if;
      select * into v_l from lineas_venta where id = coalesce(v_art.linea_venta_id, (select id from lineas_venta where codigo = 'REP'));
      v_costo := case when v_art.tipo = 'CONTABLE' then coalesce((select costo from articulos_costos where articulo_id = v_art.id), 0) else 0 end;
      if v_costo <= 0 then raise exception 'Línea %: % no tiene costo en el kardex; pida a bodega que lo registre antes de cotizarlo.', i, v_art.nombre; end if;
      v_desc_txt := v_art.codigo || ' · ' || v_art.nombre;
    elsif x->>'tipo' = 'trabajo' then
      select i2.*, s.taller, s.nombre as sistema into v_inv from intervenciones i2 join sistemas s on s.id = i2.sistema_id where i2.id = (x->>'intervencion_id')::uuid;
      if v_inv.id is null then raise exception 'Línea %: trabajo no encontrado.', i; end if;
      select * into v_l from lineas_venta where codigo = case when v_inv.taller = 'soldadura' then 'MOS' else 'MOM' end;
      v_horas := v_inv.horas_estandar; v_inv_id := v_inv.id;
      v_costo := round(v_inv.horas_estandar * costo_hora_venta(v_inv.taller), 4);
      v_desc_txt := v_inv.sistema || ' · ' || v_inv.nombre;
    elsif x->>'tipo' = 'libre' then
      select * into v_l from lineas_venta where id = coalesce(nullif(x->>'linea_venta_id', '')::uuid, (select id from lineas_venta where codigo = 'OTR'));
      if coalesce(trim(x->>'descripcion'), '') = '' then raise exception 'Línea %: escriba la descripción.', i; end if;
      v_costo := coalesce(_num(x->>'costo'), 0);
      v_desc_txt := trim(x->>'descripcion');
    else raise exception 'Línea %: tipo no válido.', i;
    end if;
    select * into v_mo, v_mm from _margenes_tarifa(v_tar.id, v_l.id);
    if x->>'tipo' = 'trabajo' then
      -- Mano de obra: horas × precio de la hora de la tarifa (ya incluye la ganancia). El mínimo para descuento sale del costo interno y el margen mínimo.
      v_lista := greatest(_redondeo_venta(v_horas * case when v_inv.taller = 'soldadura' then v_tar.precio_hora_soldadura else v_tar.precio_hora_mecanica end),
                          coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      if v_lista <= 0 then raise exception 'Falta el precio de la hora de % en la tarifa %.', v_inv.taller, v_tar.nombre; end if;
      v_min := case when v_costo > 0 then least(v_lista, _precio_con_margen(v_costo, v_mm)) else v_lista end;
    elsif x->>'tipo' = 'libre' and v_costo <= 0 then
      v_lista := _redondeo_venta(coalesce(_num(x->>'precio'), 0)); v_min := v_lista;
      if v_lista <= 0 then raise exception 'Línea %: escriba el precio o el costo.', i; end if;
      if v_desc > 0 then raise exception 'Línea %: a una línea libre sin costo no se le da descuento (no se sabe si sigue siendo rentable).', i; end if;
    else
      v_lista := greatest(_precio_con_margen(v_costo, v_mo), coalesce(_redondeo_venta(nullif(_num(x->>'precio'), 0)), 0));
      v_min := least(v_lista, _precio_con_margen(v_costo, v_mm));
    end if;
    v_pu := round(v_lista * (1 - v_desc / 100), 2);
    if v_pu < v_min then
      raise exception 'Línea % (%): con % %% de descuento el precio ($%) queda debajo del mínimo rentable ($%). Descuento máximo: % %%.',
        i, v_desc_txt, v_desc, v_pu, v_min, floor((1 - v_min / v_lista) * 1000) / 10;
    end if;
    if v_desc > 0 then v_hay_desc := true; end if;
    insert into ventas_cotizacion_lineas (cotizacion_id, orden, tipo, articulo_id, intervencion_id, linea_venta_id, descripcion, cantidad, horas,
                                          costo_unitario, precio_lista, precio_minimo, descuento_pct, precio_unitario, subtotal)
    values (c.id, i, x->>'tipo', v_art.id, v_inv_id, v_l.id, coalesce(nullif(trim(x->>'descripcion'), ''), v_desc_txt), v_cant, v_horas,
            v_costo, v_lista, v_min, v_desc, v_pu, round(v_pu * v_cant, 2));
  end loop;
  update ventas_cotizaciones q set
         subtotal_lista = s.lista, descuento = s.lista - s.sub, subtotal = s.sub, iva = round(s.sub * q.iva_pct / 100, 2), total = s.sub + round(s.sub * q.iva_pct / 100, 2),
         costo = s.costo, con_descuento = v_hay_desc
    from (select round(sum(precio_lista * cantidad), 2) lista, sum(subtotal) sub, round(sum(costo_unitario * cantidad), 2) costo
            from ventas_cotizacion_lineas where cotizacion_id = c.id and not anulado) s
   where q.id = c.id returning q.* into c;
  if v_edicion then
    insert into ventas_cotizacion_ediciones (cotizacion_id, estado, motivo, total_antes, total_despues)
    values (c.id, c.estado, trim(p->>'motivo_edicion'), v_antes, c.total);
  end if;
  return jsonb_build_object('id', c.id, 'numero', c.numero, 'total', c.total, 'con_descuento', c.con_descuento, 'editada', v_edicion);
end $$;

create or replace view v_ventas_ediciones as
select e.id, e.cotizacion_id, e.estado, e.motivo, e.total_antes, e.total_despues, e.creado_en, u.nombre_completo as editado_por
  from ventas_cotizacion_ediciones e left join usuarios u on u.id = e.creado_por
 where not e.anulado and (select ve_ventas());
grant select on v_ventas_ediciones to authenticated;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 039_trabajos_bloques.sql
-- =====================================================================
-- 039 · Registro diario de trabajos por BLOQUES de tiempo.
-- El tempario se queda como está (referencia y precio de ventas). En la cápsula solo se ASIGNA el trabajo y el técnico
-- (sin tiempo). Cuando se sabe cuánto tomó, en la OT se registran los bloques de 0:30 (parámetro minutos_bloque_trabajo):
--   DESMONTAJE DE FRENOS · 0:30 × 5 = 2:30.  No se puede terminar un trabajo sin su tiempo. Sin complejidad.
-- Los trabajos registrados antes siguen con su cálculo anterior (tempario × cantidad × complejidad).
-- (Después de 038.) Se puede correr más de una vez.
-- =====================================================================

insert into configuracion (clave, valor, tipo_dato, descripcion) values
 ('minutos_bloque_trabajo', '30', 'numero', 'Trabajos en la OT: minutos de cada bloque de tiempo (cada trabajo se registra como bloques × estos minutos).')
on conflict (clave) do nothing;

alter table ot_trabajos add column if not exists modo_horas text not null default 'tempario';
alter table ot_trabajos drop constraint if exists ot_trabajos_modo_horas_check;
alter table ot_trabajos add constraint ot_trabajos_modo_horas_check check (modo_horas in ('tempario','bloques'));
alter table ot_trabajos alter column modo_horas set default 'bloques';   -- los nuevos van por bloques
alter table ot_trabajos add column if not exists horas_tempario numeric(6,2);
-- Por bloques, el trabajo nace con 0 bloques (tiempo por registrar)
alter table ot_trabajos drop constraint if exists ot_trabajos_cantidad_check;
alter table ot_trabajos add constraint ot_trabajos_cantidad_check check (cantidad > 0 or (modo_horas = 'bloques' and cantidad = 0));
-- Rellena el tempario de referencia en los trabajos que ya existen (también los de OT cerradas):
-- se apagan un momento las reglas de la tabla, solo para este relleno, y se vuelven a encender.
do $$
begin
  alter table ot_trabajos disable trigger user;
  update ot_trabajos t set horas_tempario = i.horas_estandar from intervenciones i where i.id = t.intervencion_id and t.horas_tempario is null;
  alter table ot_trabajos enable trigger user;
exception when others then
  alter table ot_trabajos enable trigger user;
  raise;
end $$;
comment on column ot_trabajos.modo_horas is 'bloques = horas_unitarias es el bloque (0:30) y cantidad = número de bloques; tempario = cálculo anterior (tempario × cantidad × complejidad).';
comment on column ot_trabajos.horas_tempario is 'Horas del tempario del trabajo (referencia; en modo bloques no se usa para producción).';
comment on column ot_trabajos.cantidad is 'En modo bloques: cuántos bloques de tiempo tomó el trabajo (0 = todavía sin registrar). En modo tempario: unidades.';

-- Trabajo: copia nombres del catálogo y calcula las horas según el modo.
create or replace function tg_ot_trabajo() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sis sistemas; v_int intervenciones; v_el elementos; v_com complejidades;
begin
  if tg_op = 'UPDATE' then new.modo_horas := old.modo_horas; end if;   -- el modo no cambia después de creado
  if tg_op = 'INSERT' or new.intervencion_id is distinct from old.intervencion_id or new.elemento_id is distinct from old.elemento_id then
    select * into v_int from intervenciones where id = new.intervencion_id;
    select * into v_sis from sistemas where id = v_int.sistema_id;
    if v_int.id is null then raise exception 'Intervención no encontrada.'; end if;
    if tg_op = 'INSERT' and not v_int.activo then raise exception 'La intervención "%" está desactivada en el catálogo.', v_int.nombre; end if;
    new.sistema_id := v_sis.id; new.taller := v_sis.taller; new.sistema_nombre := v_sis.nombre;
    new.intervencion_nombre := v_int.nombre; new.horas_tempario := v_int.horas_estandar;
    new.horas_unitarias := case when new.modo_horas = 'bloques' then round(parametro_num('minutos_bloque_trabajo', 30) / 60.0, 2) else v_int.horas_estandar end;
    if new.elemento_id is not null then
      select * into v_el from elementos where id = new.elemento_id;
      if v_el.sistema_id is distinct from v_sis.id then raise exception 'El elemento no pertenece a la cápsula %.', v_sis.nombre; end if;
      new.elemento_nombre := v_el.nombre;
    else
      new.elemento_nombre := null;
    end if;
  else
    select * into v_sis from sistemas where id = new.sistema_id;
  end if;
  if new.modo_horas = 'bloques' then
    -- Por bloques no hay complejidad: el tiempo real ya se refleja en el número de bloques
    if new.cantidad <> round(new.cantidad) then raise exception 'Los bloques de tiempo van en números enteros (1, 2, 3…).'; end if;
    if new.estado = 'terminado' and new.cantidad = 0 then
      raise exception 'Registre el tiempo del trabajo #% (bloques de 0:30) antes de marcarlo terminado.', new.numero_linea;
    end if;
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  elsif v_sis.aplica_complejidad then
    if new.complejidad_id is null then
      select * into v_com from complejidades where codigo = 'moderado';
      new.complejidad_id := v_com.id;
    end if;
    if tg_op = 'INSERT' or new.complejidad_id is distinct from old.complejidad_id then
      select * into v_com from complejidades where id = new.complejidad_id;
      new.complejidad_nombre := v_com.nombre; new.multiplicador := coalesce(v_com.multiplicador, 1);
    end if;
  else
    new.complejidad_id := null; new.complejidad_nombre := null; new.multiplicador := 1;
  end if;
  new.horas_estandar := round(new.horas_unitarias * new.cantidad * new.multiplicador, 2);
  if new.taller <> 'soldadura' then new.material_base := null; end if;
  if new.estado = 'terminado' and (tg_op = 'INSERT' or old.estado <> 'terminado') then
    new.terminado_en := now(); new.terminado_por := usuario_actual();
  elsif new.estado <> 'terminado' then
    new.terminado_en := null; new.terminado_por := null;
  end if;
  return new;
end $$;

-- La vista de trabajos de la OT trae también el modo y las horas del tempario.
drop view if exists v_ot_trabajos;
create view v_ot_trabajos with (security_invoker = true) as
select t.*,
       coalesce((select jsonb_agg(jsonb_build_object('tecnico_id', tt.tecnico_id, 'codigo', te.codigo, 'nombre', te.nombres,
                                                     'porcentaje', tt.porcentaje, 'horas', tt.horas) order by te.codigo)
                   from ot_trabajo_tecnicos tt join tecnicos te on te.id = tt.tecnico_id
                  where tt.trabajo_id = t.id and not tt.anulado), '[]'::jsonb) as tecnicos,
       s.numero_linea as solicitud_linea, s.descripcion as solicitud_descripcion,
       h.numero_linea as hallazgo_linea, h.descripcion as hallazgo_descripcion
  from ot_trabajos t
  left join ot_solicitudes s on s.id = t.solicitud_id
  left join ot_hallazgos h on h.id = t.hallazgo_id;
grant select on v_ot_trabajos to authenticated;
revoke all on v_ot_trabajos from anon;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 040_recepcion_unificada.sql
-- =====================================================================
-- 040 · Recepción unificada: el asesor registra en la recepción lo que dice el chofer y los hallazgos.
-- Los hallazgos ya no se aprueban: quedan "por atender" hasta que se registra su trabajo (o se descartan).
-- El técnico asignado (y el líder de taller) también puede anotar hallazgos cuando revisa la unidad.
-- (Después de 039.) Se puede correr más de una vez.
-- =====================================================================

comment on column ot_hallazgos.estado is 'pendiente = por atender | aprobado = atendido (tiene trabajo con origen hallazgo) | descartado. Ya no hay aprobación previa.';

-- Abrir la OT: además de la solicitud del chofer, acepta los hallazgos de la recepción. p.hallazgos: [{descripcion, taller}]
create or replace function abrir_ot(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_ot ordenes_trabajo; v_veh vehiculos; v_abierta text; v_tipo text := coalesce(p->>'motivo_ingreso','correctivo');
        v_item jsonb; v_dano jsonb; v_sol jsonb; n int := 0;
begin
  if not tiene_permiso('operar_ot') then raise exception 'Su usuario no puede abrir órdenes de trabajo.'; end if;
  select * into v_ot from ordenes_trabajo where id_local = (p->>'id_local')::uuid;
  if found then return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero); end if;
  if nullif(p->>'vehiculo_id','') is not null then
    select * into v_veh from vehiculos where id = (p->>'vehiculo_id')::uuid;
    if not found then raise exception 'Vehículo no encontrado.'; end if;
    if p->>'lectura' is null then raise exception 'Falta el kilometraje (u horómetro) de ingreso.'; end if;
    if (p->>'lectura')::numeric < v_veh.lectura_actual then
      raise exception 'La lectura (%) es menor a la última registrada para % (%).', p->>'lectura', v_veh.codigo, v_veh.lectura_actual;
    end if;
    select numero into v_abierta from ordenes_trabajo where vehiculo_id = v_veh.id and estado <> 'entregado' and not anulado limit 1;
    if v_abierta is not null then
      raise exception 'El vehículo % ya tiene la orden % abierta. Ciérrela o anúlela antes de abrir otra.', v_veh.codigo, v_abierta;
    end if;
  elsif v_tipo <> 'fabricacion' then
    raise exception 'Elija el vehículo. Solo una OT de fabricación para stock puede ir sin vehículo.';
  end if;
  if v_tipo = 'fabricacion' and coalesce(trim(p->>'fabricacion_descripcion'), '') = '' and v_veh.id is null then
    raise exception 'Describa qué se fabrica (ej. 5 portallantas).';
  end if;

  insert into ordenes_trabajo (numero, id_local, formato, vehiculo_id, conductor_id, lectura, motivo_ingreso, falla_reportada,
         prioridad, inmovilizado, estado, jefe_taller_id, fecha_apertura, combustible, fabricacion_descripcion, fabricacion_cantidad,
         centro_costo_id, cliente_id, observaciones_recepcion)
  values (siguiente_numero('OT'), (p->>'id_local')::uuid, 'segmentos', v_veh.id, nullif(p->>'conductor_id','')::uuid,
          (p->>'lectura')::numeric, v_tipo, p->>'falla_reportada', coalesce(p->>'prioridad','media'),
          coalesce((p->>'inmovilizado')::boolean, false), 'recepcion',
          case when rol_actual() = 'supervisor' then usuario_actual() end,
          coalesce((p->>'fecha_hora')::timestamptz, now()), nullif(p->>'combustible',''),
          nullif(p->>'fabricacion_descripcion',''), nullif(p->>'fabricacion_cantidad','')::int,
          v_veh.centro_costo_id, case when v_veh.propiedad = 'rentado' then v_veh.cliente_id end, nullif(p->>'observaciones','') )
  returning * into v_ot;

  for v_item in select * from jsonb_array_elements(coalesce(p->'checklist','[]'::jsonb)) loop
    if v_item->>'resultado' is not null then
      insert into ot_checklist (orden_trabajo_id, item_checklist_id, resultado, observacion)
      values (v_ot.id, (v_item->>'item_checklist_id')::uuid, v_item->>'resultado', v_item->>'observacion');
    end if;
  end loop;
  for v_dano in select * from jsonb_array_elements(coalesce(p->'danos','[]'::jsonb)) loop
    insert into danos_vehiculo (vehiculo_id, orden_trabajo_id, numero_marca, vista, posicion_x, posicion_y, tipo_dano, descripcion)
    values (v_veh.id, v_ot.id, (v_dano->>'numero_marca')::int, v_dano->>'vista', (v_dano->>'posicion_x')::numeric,
            (v_dano->>'posicion_y')::numeric, v_dano->>'tipo_dano', v_dano->>'descripcion');
  end loop;
  for v_sol in select * from jsonb_array_elements(coalesce(p->'solicitudes','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      n := n + 1;
      insert into ot_solicitudes (orden_trabajo_id, numero_linea, descripcion, taller_sugerido)
      values (v_ot.id, n, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller_sugerido','mecanica'));
    end if;
  end loop;
  -- Hallazgos que el asesor ve al recibir la unidad (sin aprobación)
  for v_sol in select * from jsonb_array_elements(coalesce(p->'hallazgos','[]'::jsonb)) loop
    if coalesce(trim(v_sol->>'descripcion'),'') <> '' then
      insert into ot_hallazgos (orden_trabajo_id, descripcion, taller)
      values (v_ot.id, trim(v_sol->>'descripcion'), coalesce(v_sol->>'taller','mecanica'));
    end if;
  end loop;
  insert into historial_estados_ot (orden_trabajo_id, estado_anterior, estado_nuevo, fecha_hora, usuario_id, comentario)
  values (v_ot.id, null, 'recepcion', v_ot.fecha_apertura, usuario_actual(), 'Ingreso al taller');
  if v_veh.id is not null then
    update vehiculos set lectura_actual = v_ot.lectura, lectura_actual_fecha = v_ot.fecha_apertura,
           conductor_asignado_id = coalesce(conductor_asignado_id, v_ot.conductor_id)
     where id = v_veh.id and lectura_actual <= v_ot.lectura;
  end if;
  return jsonb_build_object('ot_id', v_ot.id, 'ot_numero', v_ot.numero);
end $$;

-- Anotar un hallazgo: quien opera la OT, el técnico asignado a la OT o el líder de taller.
create or replace function registrar_hallazgo_ot(p_ot uuid, p_descripcion text, p_taller text default 'mecanica') returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not (tiene_permiso('operar_ot') or asignado_a_ot(p_ot) or rol_actual() = 'lider_taller') then
    raise exception 'Los hallazgos los anotan el asesor, el líder de taller o el técnico asignado a la OT.';
  end if;
  if not ot_abierta(p_ot) then raise exception 'La OT está cerrada o anulada.'; end if;
  if coalesce(length(trim(p_descripcion)), 0) < 3 then raise exception 'Describa el hallazgo.'; end if;
  if p_taller not in ('mecanica','soldadura') then raise exception 'Taller no válido.'; end if;
  insert into ot_hallazgos (orden_trabajo_id, descripcion, taller) values (p_ot, trim(p_descripcion), p_taller) returning id into v_id;
  return v_id;
end $$;
revoke all on function registrar_hallazgo_ot(uuid, text, text) from public, anon;
grant execute on function registrar_hallazgo_ot(uuid, text, text) to authenticated;
notify pgrst, 'reload schema';

-- >>>>>>>>>>>>>>>>>>>> 041_sincronizar_flota.sql
-- =====================================================================
-- 041 · Sincronización con el sistema de flota de la empresa (API "flota/unidades").
-- Una tarea automática de GitHub lee la API cada hora y llama a sincronizar_flota() con la respuesta.
-- El sistema de flota MANDA en: código, placa, datos del vehículo, kilometraje, chofer asignado y su teléfono.
-- El taller MANDA en: si la unidad está en taller o parada (estado). El "estado de flota" de ellos se guarda como información.
-- Nada se borra: una unidad que deja de venir solo se informa. (Después de 040.) Se puede correr más de una vez.
-- =====================================================================

alter table vehiculos add column if not exists externo_id integer;
alter table vehiculos add column if not exists estado_flota text;
alter table vehiculos add column if not exists estado_flota_label text;
alter table vehiculos add column if not exists observaciones_flota text;
alter table vehiculos add column if not exists es_fga boolean;
alter table vehiculos add column if not exists tiene_rastreo boolean;
alter table vehiculos add column if not exists asignado_logistica boolean;
alter table vehiculos add column if not exists tipo_combustible text;
alter table vehiculos add column if not exists turno_hoy jsonb;
alter table vehiculos add column if not exists sincronizado_en timestamptz;
create unique index if not exists vehiculos_externo on vehiculos (externo_id) where externo_id is not null;
comment on column vehiculos.externo_id is 'Id de la unidad en el sistema de flota de la empresa (sincronización).';
comment on column vehiculos.estado_flota_label is 'Estado según el sistema de flota (CHOFER LIBRE, EN CAMARONERA, TALLER PARADO…). Informativo: el estado del taller es "estado".';
comment on column vehiculos.turno_hoy is 'Asignación del día según el sistema de flota (cliente, camaronera, destino, bines).';

alter table conductores add column if not exists externo_id integer;
alter table conductores add column if not exists telefono_wa text;
alter table conductores add column if not exists sincronizado_en timestamptz;
comment on column conductores.telefono_wa is 'Número para WhatsApp con código de país (ej. 5939…), del sistema de flota.';

create table if not exists flota_sincronizaciones (
  id                  uuid primary key default gen_random_uuid(),
  origen              text not null check (origen in ('automatica','archivo')),
  total               integer not null default 0,
  nuevas              integer not null default 0,
  actualizadas        integer not null default 0,
  km_actualizados     integer not null default 0,
  choferes_nuevos     integer not null default 0,
  cambios_chofer      integer not null default 0,
  no_vinieron         integer not null default 0,
  detalle             jsonb not null default '{}',
  creado_en           timestamptz not null default now(),
  creado_por          uuid references usuarios(id),
  actualizado_en      timestamptz,
  actualizado_por     uuid references usuarios(id)
);
comment on table flota_sincronizaciones is 'Bitácora de cada sincronización con el sistema de flota: cuántas unidades llegaron, nuevas, cambios de km y de chofer.';
do $$ begin perform aplicar_reglas_comunes(); end $$;
alter table flota_sincronizaciones enable row level security;
drop policy if exists leer on flota_sincronizaciones;
create policy leer on flota_sincronizaciones for select to authenticated using ((select es_jefe()));
grant select on flota_sincronizaciones to authenticated;
revoke insert, update, delete on flota_sincronizaciones from authenticated;

-- p = la respuesta completa de la API ({ status, resumen, unidades: [...] }). p_origen: 'automatica' | 'archivo'.
create or replace function sincronizar_flota(p jsonb, p_origen text default 'automatica') returns jsonb
language plpgsql security definer set search_path = public as $$
declare u jsonb; ch jsonb; v vehiculos; antes vehiculos; c conductores; v_tipo uuid; v_pref text; v_km numeric; v_cod text; v_placa text;
        n_tot int := 0; n_new int := 0; n_upd int := 0; n_km int := 0; n_ch_new int := 0; n_ch_cambio int := 0;
        v_vistos uuid[] := '{}'; v_nuevas text[] := '{}'; v_cambio_ch text[] := '{}'; v_no_vinieron text[]; v_palabras text[]; v_cond uuid; r jsonb;
begin
  -- Solo la tarea automática (conexión directa a la base) o el maestro
  if usuario_actual() is not null and not es_maestro() then raise exception 'La sincronización de la flota la hace la tarea automática o el maestro.'; end if;
  if jsonb_typeof(p->'unidades') is distinct from 'array' then raise exception 'La respuesta no trae la lista de unidades.'; end if;
  if jsonb_array_length(p->'unidades') = 0 then raise exception 'La respuesta vino sin unidades: no se sincroniza (por seguridad).'; end if;
  for u in select * from jsonb_array_elements(p->'unidades') loop
    v_cod := upper(trim(u->>'codigo')); v_placa := nullif(upper(trim(u->>'placa')), '');
    continue when coalesce(v_cod, '') = '';
    n_tot := n_tot + 1;
    v_km := nullif(_num(u->>'kilometraje_actual'), 0);
    v_pref := substring(v_cod from '^[A-Z]+');
    select id into v_tipo from tipos_vehiculo where prefijo_codigo = v_pref order by nombre limit 1;
    -- Chofer: por cédula
    v_cond := null; ch := u->'chofer';
    if coalesce((u->>'tiene_chofer')::boolean, false) and length(coalesce(trim(ch->>'cedula'), '')) >= 10 then
      select * into c from conductores where cedula = trim(ch->>'cedula');
      if c.id is null then
        v_palabras := regexp_split_to_array(upper(trim(ch->>'nombre')), '\s+');
        insert into conductores (cedula, apellidos, nombres, telefono, telefono_wa, externo_id, activo, sincronizado_en)
        values (trim(ch->>'cedula'),
                array_to_string(v_palabras[1:least(2, greatest(array_length(v_palabras, 1) - 1, 1))], ' '),
                coalesce(nullif(array_to_string(v_palabras[least(2, greatest(array_length(v_palabras, 1) - 1, 1)) + 1:], ' '), ''), array_to_string(v_palabras, ' ')),
                nullif(trim(ch->>'celular'), ''), nullif(trim(ch->>'telefono_wa'), ''), nullif(ch->>'id', '')::int, true, now())
        returning * into c;
        n_ch_new := n_ch_new + 1;
      else
        update conductores set telefono = coalesce(nullif(trim(ch->>'celular'), ''), telefono), telefono_wa = coalesce(nullif(trim(ch->>'telefono_wa'), ''), telefono_wa),
               externo_id = coalesce(nullif(ch->>'id', '')::int, externo_id), activo = true, sincronizado_en = now()
         where id = c.id returning * into c;
      end if;
      v_cond := c.id;
    end if;
    -- Unidad: por id externo, código o placa
    select * into antes from vehiculos where externo_id = nullif(u->>'id', '')::int;
    if antes.id is null then select * into antes from vehiculos where upper(codigo) = v_cod; end if;
    if antes.id is null and v_placa is not null then select * into antes from vehiculos where upper(placa) = v_placa; end if;
    if antes.id is null then
      if v_tipo is null then raise exception 'La unidad % tiene un prefijo (%) que no está en Maestros → Tipos de vehículo.', v_cod, v_pref; end if;
      insert into vehiculos (codigo, placa, tipo_vehiculo_id, marca, modelo, anio, numero_chasis, numero_motor, color, lectura_actual, lectura_actual_fecha,
                             tonelaje, capacidad_bines, conductor_asignado_id, externo_id, estado, propiedad)
      values (v_cod, v_placa, v_tipo, nullif(trim(u->>'marca'), ''), nullif(trim(u->>'modelo'), ''), nullif(u->>'anio', '')::int,
              nullif(trim(u->>'chasis'), ''), nullif(trim(u->>'motor'), ''), nullif(trim(u->>'color'), ''), coalesce(v_km, 0), case when v_km is not null then now() end,
              nullif(_num(u->>'tonelaje'), 0), nullif(u->>'capacidad_bines', '')::int, v_cond, nullif(u->>'id', '')::int, 'activo', 'propio')
      returning * into v;
      n_new := n_new + 1; v_nuevas := v_nuevas || v_cod;
    else
      update vehiculos set
        externo_id = coalesce(nullif(u->>'id', '')::int, externo_id),
        placa = case when v_placa is not null and not exists (select 1 from vehiculos x where upper(x.placa) = v_placa and x.id <> antes.id) then v_placa else placa end,
        marca = coalesce(nullif(trim(u->>'marca'), ''), marca), modelo = coalesce(nullif(trim(u->>'modelo'), ''), modelo),
        anio = coalesce(nullif(u->>'anio', '')::int, anio), numero_chasis = coalesce(nullif(trim(u->>'chasis'), ''), numero_chasis),
        numero_motor = coalesce(nullif(trim(u->>'motor'), ''), numero_motor), color = coalesce(nullif(trim(u->>'color'), ''), color),
        tonelaje = coalesce(nullif(_num(u->>'tonelaje'), 0), tonelaje), capacidad_bines = coalesce(nullif(u->>'capacidad_bines', '')::int, capacidad_bines),
        -- el km solo sube (nunca se baja lo que registró el taller)
        lectura_actual = case when v_km > coalesce(lectura_actual, 0) then v_km else lectura_actual end,
        lectura_actual_fecha = case when v_km > coalesce(lectura_actual, 0) then now() else lectura_actual_fecha end,
        conductor_asignado_id = v_cond
       where id = antes.id returning * into v;
      if v.lectura_actual is distinct from antes.lectura_actual then n_km := n_km + 1; end if;
      if v.conductor_asignado_id is distinct from antes.conductor_asignado_id then n_ch_cambio := n_ch_cambio + 1; v_cambio_ch := v_cambio_ch || v_cod; end if;
      if (v.placa, v.marca, v.modelo, v.anio, v.numero_chasis, v.numero_motor, v.color, v.tonelaje, v.capacidad_bines, v.lectura_actual, v.conductor_asignado_id)
         is distinct from (antes.placa, antes.marca, antes.modelo, antes.anio, antes.numero_chasis, antes.numero_motor, antes.color, antes.tonelaje, antes.capacidad_bines, antes.lectura_actual, antes.conductor_asignado_id) then
        n_upd := n_upd + 1;
      end if;
    end if;
    -- Información del sistema de flota (no cambia el estado del taller)
    update vehiculos set estado_flota = nullif(u->>'estado_flota', ''), estado_flota_label = nullif(u->>'estado_flota_label', ''),
           observaciones_flota = nullif(trim(u->>'observaciones_flota'), ''), es_fga = (u->>'es_fga')::boolean, tiene_rastreo = (u->>'tiene_rastreo')::boolean,
           asignado_logistica = (u->>'asignado_a_logistica')::boolean, tipo_combustible = nullif(u->>'tipo_combustible', ''),
           turno_hoy = case when jsonb_typeof(u->'turno_hoy') = 'object' then u->'turno_hoy' end, sincronizado_en = now()
     where id = v.id;
    v_vistos := v_vistos || v.id;
  end loop;
  -- Unidades del taller que el sistema de flota ya no trae (solo se informa; nada se borra)
  select coalesce(array_agg(codigo order by codigo), '{}') into v_no_vinieron from vehiculos
   where externo_id is not null and id <> all(v_vistos) and estado not in ('venta');
  r := jsonb_build_object('total', n_tot, 'nuevas', n_new, 'actualizadas', n_upd, 'km_actualizados', n_km, 'choferes_nuevos', n_ch_new,
                          'cambios_chofer', n_ch_cambio, 'no_vinieron', coalesce(array_length(v_no_vinieron, 1), 0));
  insert into flota_sincronizaciones (origen, total, nuevas, actualizadas, km_actualizados, choferes_nuevos, cambios_chofer, no_vinieron, detalle)
  values (case when p_origen = 'archivo' then 'archivo' else 'automatica' end, n_tot, n_new, n_upd, n_km, n_ch_new, n_ch_cambio, coalesce(array_length(v_no_vinieron, 1), 0),
          jsonb_build_object('nuevas', to_jsonb(v_nuevas), 'cambio_chofer', to_jsonb(v_cambio_ch), 'no_vinieron', to_jsonb(v_no_vinieron),
                             'fecha_consulta', p->>'fecha_consulta', 'resumen', p->'resumen'));
  return r;
end $$;
revoke all on function sincronizar_flota(jsonb, text) from public, anon;
grant execute on function sincronizar_flota(jsonb, text) to authenticated;
notify pgrst, 'reload schema';
