// Menú principal (cápsulas del menú lateral). Cada rol ve solo lo suyo.
import type { Permiso, Rol, Taller } from './tipos'

export interface ItemMenu {
  k: string; n: string; icono: string; ruta: string
  descripcion?: string        // qué traerá (pantalla "próximamente")
  ver: (rol: Rol, tiene: (p: Permiso) => boolean, taller?: Taller | null, friccion?: boolean) => boolean
}

/** Cápsulas que ve un usuario (las mismas en el menú lateral y en la pantalla de inicio). */
export const menuDe = (u: { rol: Rol; taller?: Taller | null; friccion?: boolean }, tiene: (p: Permiso) => boolean) => MENU.filter(m => m.ver(u.rol, tiene, u.taller, u.friccion))

const operan = (r: Rol) => r === 'maestro' || r === 'gerente' || r === 'supervisor'

export const MENU: ItemMenu[] = [
  { k: 'inicio', n: 'Inicio', icono: 'fa-house', ruta: '/', ver: r => r !== 'proveedor' && r !== 'supervisor_montacargas' && r !== 'rrhh' },
  { k: 'portal', n: 'Portal de proveedores', icono: 'fa-handshake', ruta: '/proveedor', ver: r => r === 'proveedor' },
  { k: 'perfil', n: 'Perfil profesional', icono: 'fa-id-card', ruta: '/perfil', ver: r => r === 'tecnico' },
  { k: 'actas', n: 'Actas de unidades', icono: 'fa-file-signature', ruta: '/actas', ver: (r, t) => t('actas') || t('gestion_personal') || t('rrhh') || r === 'coordinador_flota',
    descripcion: 'Actas de entrega y recepción de unidades: accesorios, llantas, daños, firmas y descuentos a choferes.' },
  { k: 'flota', n: 'Flota y parados', icono: 'fa-truck-fast', ruta: '/flota', ver: r => !['tecnico', 'proveedor', 'ventas', 'analista', 'solumar', 'rrhh', 'bodega_soldadura', 'operador_montacargas', 'supervisor_montacargas', 'jefe_montacargas'].includes(r),
    descripcion: 'Ficha de cada unidad, tabla de parados, cuadrilla de revisión y unidades listas para asignación.' },
  { k: 'tablero_dia', n: 'Atención del día', icono: 'fa-tv', ruta: '/tablero-dia', ver: r => !['tecnico', 'proveedor', 'ventas', 'analista', 'solumar', 'rrhh', 'controlista', 'bodega_soldadura', 'operador_montacargas', 'supervisor_montacargas', 'jefe_montacargas'].includes(r),
    descripcion: 'Tablero para flota propia: unidades en atención, llamados y parados, automático con las OT.' },
  { k: 'ot', n: 'Órdenes de trabajo', icono: 'fa-clipboard-list', ruta: '/ot', ver: r => !['controlista', 'proveedor', 'analista', 'solumar', 'rrhh', 'operador_montacargas', 'supervisor_montacargas'].includes(r),
    descripcion: 'La OT por segmentos: vehículo y recepción, solicitud del chofer, hallazgos, trabajos de mecánica y de soldadura, repuestos, terceros y observaciones de técnicos.' },
  { k: 'ot_cuadrilla', n: 'OT de cuadrilla', icono: 'fa-people-carry-box', ruta: '/ot-cuadrilla', ver: (_r, t) => t('ot_cuadrilla') && !t('operar_ot'),
    descripcion: 'Abrir órdenes de trabajo de la cuadrilla y ver cómo avanzan.' },
  { k: 'montacargas', n: 'Montacargas', icono: 'fa-dolly', ruta: '/montacargas', ver: (r, t) => r === 'operador_montacargas' || r === 'supervisor_montacargas' || r === 'solumar' || t('montacargas') || t('revisiones_360'),
    descripcion: 'Revisión 360 de los montacargas con calificación, operador asignado a cada equipo, novedades con su responsable y las OT de montacargas.' },
  { k: 'soldadura', n: 'Soldadura', icono: 'fa-fire-flame-curved', ruta: '/ambiente/soldadura', ver: (r, t, tl) => r === 'lider_taller' ? tl === 'soldadura' : operan(r) || t('operar_ot'),
    descripcion: 'Cápsulas de componentes estructurales sobre una OT abierta: elemento → intervención con horas → cantidad, complejidad, técnicos y observación; “Inspeccionado OK” y novedades.' },
  { k: 'mecanica', n: 'Mecánica', icono: 'fa-screwdriver-wrench', ruta: '/ambiente/mecanica', ver: (r, t, tl) => r === 'lider_taller' ? tl === 'mecanica' : operan(r) || t('operar_ot'),
    descripcion: 'El mismo formato de cápsulas que Soldadura, con los sistemas mecánicos del catálogo de Maestros.' },
  { k: 'tempario', n: 'Tempario', icono: 'fa-stopwatch', ruta: '/tempario', ver: r => ['tecnico', 'lider_taller', 'supervisor', 'maestro', 'gerente', 'jefe_montacargas'].includes(r),
    descripcion: 'Horas estándar de cada trabajo, por taller y sistema (solo consulta).' },
  { k: 'tareas', n: 'Trabajos asignados', icono: 'fa-list-check', ruta: '/mis-trabajos', ver: r => r === 'tecnico',
    descripcion: 'Sus trabajos activos en las OT donde está asignado, y el espacio para escribir su observación de técnico.' },
  { k: 'bodega', n: 'Bodega · OT abiertas', icono: 'fa-boxes-stacked', ruta: '/bodega', ver: (r, t) => r === 'maestro' || t('bodega'),
    descripcion: 'Tablero de OT abiertas para asignar repuestos: cada línea genera la salida en el kardex con la OT, el móvil y el km.' },
  { k: 'friccion', n: 'Taller de fricción', icono: 'fa-compact-disc', ruta: '/friccion', ver: (r, t, _tl, fr) => operan(r) || t('bodega') || t('compras') || !!fr,
    descripcion: 'Reconstrucción de zapatas, tambores, discos y embragues.' },
  { k: 'bodega_controlistas', n: 'Bodega de controlistas', icono: 'fa-toolbox', ruta: '/bodega-controlistas', ver: (r, t) => operan(r) || t('bodega') || t('actas'),
    descripcion: 'Repuestos e insumos que llevan los controlistas para atender unidades fuera del taller.' },
  { k: 'bodega_soldadura', n: 'Bodega de soldadura', icono: 'fa-fire-burner', ruta: '/bodega-soldadura', ver: (r, t, tl) => operan(r) || t('bodega') || t('bodega_soldadura') || (r === 'lider_taller' && tl === 'soldadura'),
    descripcion: 'Kardex propio de la bodega de soldadura: artículos con códigos propios, transferencias de bodega matriz, despachos a OT, devoluciones y compras.' },
  { k: 'inventarios', n: 'Inventarios', icono: 'fa-warehouse', ruta: '/inventarios', ver: (r, t) => r === 'maestro' || t('bodega'),
    descripcion: 'El kardex de bodega completo (mismas pestañas) y la importación de inventario_datos.json con verificación de saldos.' },
  { k: 'compras', n: 'Compras', icono: 'fa-cart-shopping', ruta: '/compras', ver: (r, t) => operan(r) || t('compras') || t('bodega') || t('bodega_soldadura'),
    descripcion: 'Solicitudes de compra, cotizaciones, aprobación, OC de Alpwin, recepción al kardex y facturas.' },
  { k: 'ventas', n: 'Ventas', icono: 'fa-hand-holding-dollar', ruta: '/ventas', ver: (r, t) => t('ventas') || operan(r),
    descripcion: 'Cotizaciones de servicios de mantenimiento a clientes externos, descuentos con aprobación y formato para facturación.' },
  { k: 'comisiones', n: 'Comisiones', icono: 'fa-sack-dollar', ruta: '/comisiones', ver: r => r === 'maestro',
    descripcion: 'Comisiones del mes sobre lo facturado: vendedores (tabla por venta y margen), técnicos (mano de obra) y jefe administrativo.' },
  { k: 'cartera', n: 'Cartera por pagar', icono: 'fa-wallet', ruta: '/cartera', ver: (r, t) => t('cartera'),
    descripcion: 'Facturas de proveedores, retenciones, criticidad, calendario y plan de pagos.' },
  { k: 'rescates', n: 'Rescates en ruta', icono: 'fa-truck-medical', ruta: '/rescates', ver: (r, t) => (r !== 'lider_taller' && r !== 'jefe_montacargas' && t('operar_ot')) || t('bodega'),
    descripcion: 'Unidades varadas en ruta: técnicos asignados, bitácora, repuestos llevados y liquidación.' },
  { k: 'misrescates', n: 'Mis rescates', icono: 'fa-truck-medical', ruta: '/rescates', ver: r => r === 'tecnico' },
  { k: 'tecnicos', n: 'Estado de técnicos', icono: 'fa-people-group', ruta: '/tecnicos', ver: (r, t) => operan(r) || t('operar_ot') || t('gestion_personal') || t('bodega'),
    descripcion: 'Cada técnico como una personita con su foto: trabajando, asignado, disponible o ausente. Al tocarla, la OT y la unidad en la que trabaja.' },
  { k: 'rrhh', n: 'Choferes nuevos', icono: 'fa-id-card-clip', ruta: '/rrhh', ver: (_r, t) => t('rrhh'),
    descripcion: 'Recursos humanos: proceso de contratación de choferes, agenda y unidades separadas para los nuevos ingresos.' },
  { k: 'personal', n: 'Gestión de personal', icono: 'fa-users-gear', ruta: '/personal', ver: (r, t) => operan(r) || t('gestion_personal'),
    descripcion: 'Asistencia diaria, novedades, días libres, vacaciones con saldo y calendario del taller, horas disponibles y utilización.' },
  { k: 'costo_km', n: 'Costo mnto. vs km', icono: 'fa-chart-line', ruta: '/costo-km', ver: r => r === 'maestro' || r === 'analista',
    descripcion: 'Tablero de costo de mantenimiento por kilómetro: por edad, por carro, por sistema, gasto diario y reporte a gerencia.' },
  { k: 'nomina', n: 'Nómina del taller', icono: 'fa-money-check-dollar', ruta: '/nomina', ver: r => r === 'maestro',
    descripcion: 'Pisos por el indicador de tiempo estándar, horas extras validadas, incentivos y costo de la hora hombre. Reporte mensual para RRHH.' },
  { k: 'calendario', n: 'Calendario y licencias', icono: 'fa-calendar-days', ruta: '/mi-calendario', ver: r => r === 'tecnico',
    descripcion: 'Su calendario, su saldo de vacaciones y la solicitud de vacaciones o días libres.' },
  { k: 'historial', n: 'Historial de trabajos', icono: 'fa-clock-rotate-left', ruta: '/mi-historial', ver: r => r === 'tecnico',
    descripcion: 'Sus intervenciones realizadas, con filtro de fechas.' },
  { k: 'produccion', n: 'Producción estándar', icono: 'fa-chart-line', ruta: '/mi-produccion', ver: r => r === 'tecnico',
    descripcion: 'Horas estándar, trabajos e imprevistos aprobados: diaria, semanal y período 24-24, con gráfico.' },
  { k: 'mensajes', n: 'Mensajes', icono: 'fa-comments', ruta: '/mensajes', ver: () => true,
    descripcion: 'Chat interno del personal: un canal General para todos y conversaciones privadas con cada compañero. Los proveedores conversan con compras.' },
  { k: 'contactos', n: 'Contactos del taller', icono: 'fa-address-book', ruta: '/contactos', ver: r => !['proveedor', 'ventas', 'analista', 'solumar', 'rrhh', 'operador_montacargas', 'supervisor_montacargas'].includes(r),
    descripcion: 'Directorio simple con los técnicos de Maestros.' },
  { k: 'tableros', n: 'Tableros y reportes', icono: 'fa-chart-pie', ruta: '/tableros', ver: r => operan(r),
    descripcion: 'Producción, taller, mecánica (costo por km, preventivos), soldadura, bodega y clientes. Todo exportable a Excel y PDF.' },
  { k: 'ingresos', n: 'Ingresos y actividad', icono: 'fa-user-clock', ruta: '/ingresos', ver: r => r === 'maestro',
    descripcion: 'Cuándo entró cada usuario del taller al sistema y qué hizo.' },
  { k: 'bitacora', n: 'Bitácora de cambios', icono: 'fa-clock-rotate-left', ruta: '/bitacora', ver: r => r === 'maestro',
    descripcion: 'Todos los cambios del sistema por fecha: qué se añadió, qué se quitó y qué se arregló.' },
  { k: 'manual', n: 'Manual', icono: 'fa-book-open', ruta: '/manual', ver: () => true,
    descripcion: 'Manual de uso con fichas cortas para su rol; el maestro también ve el manual maestro.' },
  { k: 'maestros', n: 'Maestros', icono: 'fa-database', ruta: '/maestros', ver: (r, t) => r === 'maestro' || t('editar_catalogos') }
]
