# Diccionario de datos · Sistema de taller Distrilógico

Generado desde la base de datos (vista `v_diccionario_datos`) con los scripts 001 a 137 (el 137 agrega `tecnicos.en_nomina`: quién entra en la nómina; el 136 agrega a `nomina_lineas` las columnas `grupo` —operativa o administrativa—, `fuera` y los días del período, y la función `detalle_nomina_rrhh`; 134 y 135 no tienen SQL; el 133 agrega la tabla `unidades_medida` y las columnas `asistencia.supervisor_reemplazo`, `asistencia.reemplazo_autorizado` y `tecnicos.supervisor_titular`; el 132 no agrega tablas: `ot_cierres_area.area` admite `bodega_soldadura`; el 131 no agrega tablas: permisos `cierre_mecanica_montacargas` y `ver_ot_montacargas`; el 130 no tiene SQL; el 129 no agrega tablas: solo la función `recorrido_para_tablero`; el 128 agrega `ot_cierres_area` —cierres de mecánica, soldadura y bodega de cada OT, con quién, cuándo y anulación con motivo—, `ingresos_sistema` —cada ingreso de un usuario: inicio, última vez visto, con clave o reanudando, equipo e IP—, `compras_recepciones.documento_tipo`, `compras_recepcion_items.documento_tipo` y `documento` —documento con el que llegó cada artículo: factura, nota_entrega, guia_remision, liquidacion u otro— y el tipo de OT `cuadrilla`; el 127 agrega `hunter_activos` —carros que aparecen en Hunter y su último reporte— y la vista `v_rastreo` —ok / no_en_hunter / sin_reporte para «REVISAR RASTREO»—; el 126 agrega `hunter_links` —links en vivo de Hunter: carro, link, hasta cuándo sirve y quién lo pidió—; el 125 agrega `hunter_odometro` —odómetro de Hunter por carro y día: primera y última lectura en km— y `hunter_nube` —estado de la conexión con Hunter y carros no reconocidos—; el 124 agrega a la vista `v_vehiculos` el estado de flota de SID, el turno de hoy, el chofer y `flota_actualizado_en`; el 123 agrega la columna `bitacora_auditoria.compacta`: true = solo lo que cambió, false = foto completa del día; el 122 tampoco agrega tablas; el 121 no agrega tablas: la vista `v_ventas_cotizaciones` suma `vendedor_id` y `elaborado_por`, y `ventas_cotizaciones.vendedor_id` pasa a ser solo un vendedor (rol o permiso Ventas, no maestro ni gerente) o vacío = sin vendedor; el 120 agrega la tabla `ot_reingresos_descartes` —reingresos descartados por el jefe, con motivo— y el parámetro `reingreso_dias`; el 119 agrega `vehiculos.num_baterias`, `baterias.posicion`, `baterias.retirada_en` y `baterias_movimientos.posicion`; el 118 agrega a `baterias_movimientos` la revisión de las fotos: `rev_instalada`, `rev_casco` —coincide / no_coincide—, quién y cuándo, y `rev_obs`; el 117 agrega `baterias` —cada batería por número de serie, con su estado y carro— y `baterias_movimientos` —su historia: ingreso, instalación con fotos, retiro del casco y cambios de estado—; el 116 agrega a la vista `v_ficha_tecnica` la columna `cantidad_articulo_llena`; el 115 no agrega tablas: `recorrido_hunter` también se llena desde el tablero de costo por km; el 114 suma los estados `inhabilitado`, `baja` y `vendido` a `vehiculos.estado`; el 112 agrega `inventario_visual` —categoría y capacidad del tanque para la vista visual— y `planes_compra` —plan de compra del mes—; el 111 agrega la tabla `innova_tecnicos`: qué técnico del sistema es cada código del Innova; 107 y 108 no tienen SQL; el 109 y el 110 solo agregan funciones de lectura; el 106 agrega la tabla interna `tareas_reloj`; el 105 agrega solo la vista `v_tomas_resumen`: totales de cada conteo de bodega; el 104 no agrega tablas: solo índices, la función `_ids_montacargas()` y una regla de lectura de `ordenes_trabajo` más rápida; el 102 no agrega tablas: solo la vista `v_estado_tecnicos` y dos parámetros; el 103 agrega `choferes_nuevos`, las vistas `v_choferes_nuevos` y `v_unidades_para_nuevos`, y `vehiculos.conductor_flota_id`). La app genera una versión siempre actualizada en **Maestros → Exportación y bitácora → Descargar diccionario de datos**.

**Convenciones:** todas las tablas tienen `id` (UUID), `creado_en`, `creado_por`, `actualizado_en`, `actualizado_por`. Los documentos y movimientos tienen `anulado`, `anulado_motivo`, `anulado_por`, `anulado_en`: nada se borra. Fechas `timestamptz` (se muestran en America/Guayaquil). Códigos y placas como texto.

**Permisos:** Row Level Security por rol (maestro, supervisor, bodega, bodeguero de soldadura, recursos humanos, técnico, compras, controlista, proveedor, líder de taller, gerente, ventas) y permisos extra (bodega, aprobar_ajustes, gestion_personal, ver_costos, editar_catalogos, compras, actas, aprobar_cambios_bodega, ventas, cartera, montacargas, lineas_ot, bodega_soldadura, rrhh, revisiones_360). Ver `docs/ENTREGA_TECNICA.md`.

## Tablas

- [`actas_alertas`](#actas_alertas) — Alertas de actas faltantes. Se crean y se resuelven solas (revisar_alertas_actas); nunca se borran.
- [`actas_ediciones`](#actas_ediciones) — Cada corrección de un acta de entrega o recepción: quién, cuándo, por qué (observación) y los datos antes y después.
- [`actas_entrega`](#actas_entrega) — Acta de entrega: la empresa entrega (asigna) el vehículo a un conductor. Documento independiente.
- [`actas_novedades`](#actas_novedades) — Diferencias de la recepción frente a la última entrega: accesorios perdidos o dañados (descuento al chofer), daños nuevos y llantas que empeoraron (pasan como hallazgos a la OT).
- [`actas_recepcion`](#actas_recepcion) — Acta de recepción: la empresa recibe el vehículo de un conductor (cambio de conductor, vacaciones, fin de relación, ingreso a taller…). Documento independiente.
- [`archivos`](#archivos) — Índice de firmas y fotos. La imagen vive en Google Drive (carpeta "Fotos Taller Distrilogico") o en Cloudflare R2; aquí queda la ruta, el registro al que pertenece y quién la subió.
- [`areas_taller`](#areas_taller) — Áreas que ejecutan trabajos.
- [`articulos`](#articulos) — Artículos de bodega (kardex). CONTABLE = tiene código en el sistema contable y costo; EXTRACONTABLE = solo control físico.
- [`articulos_costos`](#articulos_costos) — Costo unitario (promedio del sistema contable) de cada artículo. Solo lo ven quienes tienen el permiso Ver costos.
- [`asistencia`](#asistencia) — Asistencia diaria por técnico. horas_presentes = horas del turno o de entrada/salida, menos el descuento por atraso o permiso.
- [`ausencias`](#ausencias) — Vacaciones, días libres, permisos y licencias médicas: solicitados por el técnico (pendientes) o registrados por el supervisor (aprobados). Días calendario.
- [`bitacora_auditoria`](#bitacora_auditoria) — Registro inalterable de quién hizo qué y cuándo.
- [`bodega_controlistas`](#bodega_controlistas) — Repuestos e insumos que llevan los controlistas para atender unidades fuera del taller: transferencia desde bodega principal (sale del kardex), uso en una unidad (y su OT si tiene) y devolución (vuelve al kardex).
- [`bodega_soldadura`](#bodega_soldadura) — Bodega del taller de soldadura: transferencias desde la bodega principal (salen del kardex), consumos (por OT o generales) y devoluciones (vuelven al kardex).
- [`caja_gastos`](#caja_gastos) — Gastos pagados con caja chica, con su comprobante. Si es un repuesto o insumo (articulo_id), entra al kardex y después bodega lo despacha.
- [`caja_reposiciones`](#caja_reposiciones) — Liquidación de caja chica: gastos justificados que aprueba el maestro y contabilidad repone (comprobante).
- [`caja_vales`](#caja_vales) — Efectivo entregado a un técnico o chofer para comprar algo; rinde cuentas con los comprobantes (gastos) y el vuelto.
- [`cajas_chicas`](#cajas_chicas) — Caja chica: fondo fijo, tope por gasto (lo que pase queda por aprobar del maestro) y responsable.
- [`cambios_componentes`](#cambios_componentes) — Cambios de componentes registrados a mano o confirmados desde el kardex (aceite, caja, embrague, frenos, llantas, radiador, inyección, baterías). DESCARTADO = despacho que no era cambio.
- [`cartera_documentos`](#cartera_documentos) — Cartera por pagar del taller: facturas de proveedores (de compras y terceros de OT, o manuales con XML), con retención, vencimiento, criticidad y plan de pagos. El pago lo hace otro departamento: aquí se planifica y se registra.
- [`cartera_planes`](#cartera_planes) — Plan de pagos semanal: facturas programadas para pagar en la semana; lo aprueba el maestro o el gerente.
- [`categorias_gasto`](#categorias_gasto) — Clasificación de cada trabajo (sin montos), para contar trabajos por categoría.
- [`centros_costo`](#centros_costo) — Centros de costo a los que se carga el gasto de los vehículos.
- [`chat_lecturas`](#chat_lecturas) — 
- [`chat_mensajes`](#chat_mensajes) — Chat interno. canal = general (todos) o dm:<usuario1>:<usuario2> (conversación entre dos). Los mensajes no se borran: se anulan.
- [`checklist_entrega`](#checklist_entrega) — Resultado de cada ítem del checklist en el acta de entrega.
- [`checklist_recepcion`](#checklist_recepcion) — Resultado de cada ítem del checklist en el acta de recepción.
- [`clave_aprobacion`](#clave_aprobacion) — Clave de aprobación de ajustes del kardex, cifrada. Nadie la puede leer; se fija y se verifica con funciones.
- [`clientes`](#clientes) — Clientes a quienes se renta unidades o se atiende en el taller; se les factura cada cierto tiempo.
- [`comentarios_ot`](#comentarios_ot) — Segmento 8: observaciones de los técnicos asignados a la OT. No se editan ni se borran.
- [`complejidades`](#complejidades) — Multiplicadores de complejidad del tiempo estándar.
- [`componentes_ficha`](#componentes_ficha) — Qué se registra en la ficha técnica (aceites, filtros…). sistema = con qué mantenimiento preventivo se cambia.
- [`compras`](#compras) — Solicitudes de compra de bodega con hasta 3 proveedores y precios.
- [`compras_cotizacion_items`](#compras_cotizacion_items) — Precio unitario de cada línea en cada cotización (cuadro comparativo).
- [`compras_cotizaciones`](#compras_cotizaciones) — Cotización de un proveedor; el total sale de los precios por línea más IVA.
- [`compras_devoluciones`](#compras_devoluciones) — Lo que se devuelve al proveedor (fallado, equivocado, sobrante…). reposicion = el proveedor lo vuelve a entregar (la línea queda pendiente otra vez); nota_credito = se descuenta del pago con la nota de crédito del proveedor. Si había entrado al kardex, sale del kardex.
- [`compras_lineas`](#compras_lineas) — Qué se compra: artículo del kardex (entra solo a bodega al recibir) o descripción libre (servicios, herramientas, EPP…).
- [`compras_recepcion_items`](#compras_recepcion_items) — Cantidad recibida por línea y la entrada del kardex que generó.
- [`compras_recepciones`](#compras_recepciones) — Recepciones (totales o parciales) con su factura o guía y el E2 de bodega.
- [`compras_solicitudes`](#compras_solicitudes) — Solicitudes de compra (SC): desde la OT, desde bodega o manual. Estados: solicitado → cotizando → por_aprobar → aprobado → ordenado (OC de Alpwin) → recibido_parcial → recibido → facturado.
- [`choferes_nuevos`](#choferes_nuevos) — 103: choferes nuevos por contratación (módulo RRHH). Etapas: postulante → entrevista → prueba_manejo → documentos → induccion → listo → asignado (lo p
- [`conductores`](#conductores) — Conductores que entregan y reciben vehículos (sin usuario).
- [`configuracion`](#configuracion) — Parámetros ajustables sin tocar el programa.
- [`configuraciones_ejes`](#configuraciones_ejes) — Distribución de ejes y llantas.
- [`contadores_documento`](#contadores_documento) — Lleva la numeración correlativa por tipo y año.
- [`cuadrilla_recorrido_unidades`](#cuadrilla_recorrido_unidades) — 
- [`cuadrilla_recorridos`](#cuadrilla_recorridos) — Recorrido de la cuadrilla de controlistas para revisar en sitio las unidades sin chofer y no paradas.
- [`cuadrilla_revisiones`](#cuadrilla_revisiones) — Revisión en sitio (la misma del acta: accesorios, llantas, daños). Lista → la unidad queda Disponible para asignación; No apta → entra a la tabla de parados.
- [`danos_vehiculo`](#danos_vehiculo) — Marcas del diagrama de daños registradas en un acta de entrega o de recepción.
- [`elementos`](#elementos) — Elementos de cada sistema/cápsula (ej. Compuertas → bisagra).
- [`facturas_adjuntos`](#facturas_adjuntos) — PDF y XML de la factura que sube el proveedor en su portal. contenido = base64 (PDF) o el texto del XML. Se leen con ver_factura_adjunto().
- [`feriados`](#feriados) — Feriados: el taller trabaja y se devuelve con un día libre entre semana (suma al saldo de días libres de quien trabajó).
- [`fichas_mantenimiento`](#fichas_mantenimiento) — Ficha técnica por marca y modelo: la heredan todos los vehículos con esa marca y modelo.
- [`fichas_mantenimiento_items`](#fichas_mantenimiento_items) — Líquidos y filtros de una ficha (ficha_id) o la excepción de un vehículo (vehiculo_id). En la excepción, cantidad 0 = ese carro no lleva.
- [`flota_claves_pc`](#flota_claves_pc) — Claves de la PC que sincroniza la flota (cifradas con bcrypt). Solo una activa; las anteriores quedan desactivadas.
- [`flota_nube`](#flota_nube) — Sincronización de la flota desde Cloudflare (074): última consulta, último resultado correcto y último error.
- [`flota_pedidos_sincronizar`](#flota_pedidos_sincronizar) — Pedidos de "Sincronizar ahora" (botón en Flota). La PC de la oficina los atiende en menos de 1 minuto.
- [`flota_sincronizaciones`](#flota_sincronizaciones) — Bitácora de cada sincronización con el sistema de flota: cuántas unidades llegaron, nuevas, cambios de km y de chofer.
- [`friccion_insumos`](#friccion_insumos) — Insumos (bandas, remaches, pegamento…) que bodega principal despacha a una orden de fricción. Salen del kardex.
- [`friccion_ordenes`](#friccion_ordenes) — Cada pieza (o lote de piezas iguales) que entra al taller de fricción para reconstruir.
- [`friccion_trabajos`](#friccion_trabajos) — Trabajos que hace el taller de fricción (pieza + trabajo).
- [`herramientas_prestamos`](#herramientas_prestamos) — Préstamos de herramientas a técnicos (PENDIENTE / RECIBIDO).
- [`historial_estados_ot`](#historial_estados_ot) — Cada cambio de estado de la OT. Sirve para medir el tiempo en cada estado.
- [`historial_estados_vehiculo`](#historial_estados_vehiculo) — Tramos de cada estado del vehículo (activo, disponible, parado, venta, trámite, inhabilitado, baja, vendido) con sus fechas. Lo llena el sistema.
- [`horas_extras`](#horas_extras) — Horas extras del personal del taller. Las registra Gestión de personal y las valida el maestro; solo las validadas entran a la nómina.
- [`importaciones_kardex`](#importaciones_kardex) — Cada importación de inventario_datos.json, con su reporte de verificación de saldos.
- [`intervenciones`](#intervenciones) — Intervenciones de cada componente (cápsula), con su tiempo estándar en horas-hombre totales. Sirven para todos los elementos del componente.
- [`inv_cierres`](#inv_cierres) — Cierre de mes del kardex. CERRADO bloquea movimientos y conteos con fecha de ese mes.
- [`inv_conteos_mes`](#inv_conteos_mes) — Comparación mensual: saldo del sistema contable y conteo físico por artículo y mes.
- [`inv_toma_lineas`](#inv_toma_lineas) — Artículos de una hoja de conteo: físico contado, saldo del kardex al contar y resultado del ajuste.
- [`inv_tomas`](#inv_tomas) — Hojas de conteo (conteo cíclico): EN CONTEO → POR APROBAR → APROBADO (genera ajustes CONTEO) o ANULADO.
- [`items_checklist`](#items_checklist) — Elementos y documentos del checklist de ingreso y salida.
- [`kardex_importado`](#kardex_importado) — Colecciones del kardex anterior guardadas completas (compras, herramientas, conteos, cambios, Hunter…) hasta que su pantalla esté construida.
- [`lineas_trabajo`](#lineas_trabajo) — Cada trabajo dentro de una OT.
- [`lineas_venta`](#lineas_venta) — Líneas de venta (repuestos, llantas, lubricantes, mano de obra…) con su margen objetivo y su margen mínimo sobre el precio de venta.
- [`listas_valores`](#listas_valores) — Listas editables: causas de daño, motivos de imprevisto, de no realizado y de descarte, tipos de novedad de personal y checklists de control de calidad.
- [`llamados_taller`](#llamados_taller) — Unidades llamadas a taller que todavía no llegan (1er llamado, 2do llamado…). Cuando llega y se abre la OT, el llamado se cierra solo.
- [`llantas_registro`](#llantas_registro) — Estado de cada llanta por posición: en el acta de entrega, en la de recepción, al ingresar a la OT y las novedades de la OT con su acción.
- [`mc_asignaciones`](#mc_asignaciones) — Qué operador tiene asignado cada montacargas y desde cuándo. La asignación vigente es la que no tiene "hasta".
- [`mc_checklist_items`](#mc_checklist_items) — Puntos del checklist 360 de montacargas. Crítico = si falla, el equipo queda NO APTO.
- [`mc_inspeccion_items`](#mc_inspeccion_items) — Respuesta a cada punto del checklist 360. Observación o falla = novedad; se cierra cuando el supervisor la atiende (con comentario y OT si la hubo).
- [`mc_inspecciones`](#mc_inspecciones) — Revisiones 360 de montacargas: quién la hizo, a quién estaba asignado el equipo, horómetro, calificación sobre 100 y resultado.
- [`movimientos_inventario`](#movimientos_inventario) — Entradas y salidas de bodega. Saldo = saldo inicial + entradas − salidas. Nada se borra: se anula con motivo.
- [`nomina_lineas`](#nomina_lineas) — Una línea por técnico: indicador de tiempo estándar, piso, base, variable, horas extras validadas, incentivo, ajuste y total.
- [`nominas`](#nominas) — Nómina del taller por período (24 a 23 por defecto). Borrador se recalcula; cerrada queda fija para RRHH.
- [`notif_suscripciones`](#notif_suscripciones) — Equipos (celular o computadora) donde cada usuario activó los avisos. Si el equipo ya no responde, queda activo = false.
- [`notificaciones`](#notificaciones) — Avisos de cada usuario (campanita). Los crea el sistema con _notificar. No se borran: se marcan leídos (leida_en). clave evita repetir el mismo aviso mientras no se lea.
- [`novedades_personal`](#novedades_personal) — Novedades de la jornada (tipo de Maestros → Listas: permiso, capacitación, calamidad, llamado de atención, reconocimiento…).
- [`odometro_diario`](#odometro_diario) — Última lectura de km (u horas) de cada unidad en cada día (hora de Ecuador). Se llena sola cuando sube vehiculos.lectura_actual.
- [`ordenes_trabajo`](#ordenes_trabajo) — Orden de trabajo del taller. Se abre directamente al ingresar el vehículo; no depende de las actas.
- [`ot_actas_entrega`](#ot_actas_entrega) — Acta de entrega del vehículo: km de salida, combustible, quién recibe, checklist y firmas (imágenes guardadas en la base).
- [`ot_checklist`](#ot_checklist) — Checklist de recepción de la OT (segmento 1).
- [`ot_control_calidad`](#ot_control_calidad) — Control de calidad por taller (checklist de Maestros → Listas). Lo hace un usuario distinto de los técnicos de la OT.
- [`ot_cotizaciones`](#ot_cotizaciones) — Cotizaciones de cada trabajo de tercero (cuadro comparativo).
- [`ot_hallazgos`](#ot_hallazgos) — Segmento 3: trabajos que se encontraron en la revisión y que el chofer no reportó. Los registra el supervisor.
- [`ot_imprevistos`](#ot_imprevistos) — Imprevistos durante el trabajo. Los aprobados no le restan producción al técnico.
- [`ot_inspecciones`](#ot_inspecciones) — “Inspeccionado OK” de cada cápsula en la OT: se revisó sin novedades.
- [`ot_lineas_ventas`](#ot_lineas_ventas) — Líneas libres que el usuario de ventas agrega a la OT (descripción, cantidad y precio sin IVA), para cobrar al cliente lo que no está en el tempario.
- [`ot_recetas_cargadas`](#ot_recetas_cargadas) — Qué receta preventiva (plan e intervalo) se cargó en cada OT.
- [`ot_repuestos`](#ot_repuestos) — Segmento 6 de la OT: repuestos e insumos despachados por bodega. Cada línea genera su salida en el kardex (movimiento_id).
- [`ot_repuestos_cambios`](#ot_repuestos_cambios) — Cambios que bodega pide sobre un repuesto ya despachado a una OT (corregir o anular). Los aprueba el maestro o quien tenga aprobar_cambios_bodega.
- [`ot_repuestos_devoluciones`](#ot_repuestos_devoluciones) — Devoluciones a bodega de una línea de repuesto: cada una genera una entrada en el kardex enlazada a la OT.
- [`ot_solicitudes`](#ot_solicitudes) — Segmento 2: lo que reporta el chofer. Cada línea termina atendida, no realizada o descartada.
- [`ot_terceros`](#ot_terceros) — Segmento 7: trabajos enviados a talleres externos. Estados: cotizando → aprobado → en_taller → retornado → facturado.
- [`ot_trabajo_tecnicos`](#ot_trabajo_tecnicos) — Técnicos de cada trabajo y reparto de las horas-hombre (por defecto en partes iguales).
- [`ot_trabajos`](#ot_trabajos) — Segmentos 4 (mecánica) y 5 (soldadura): cada trabajo registrado desde las cápsulas del ambiente.
- [`parados`](#parados) — Tabla de parados: una fila por cada vez que una unidad queda parada, hasta que se libera. Días, atraso y lucro cesante se calculan solos.
- [`parados_seguimiento`](#parados_seguimiento) — Bitácora del parado: novedades, cambios de pronóstico y revisiones del jefe.
- [`parados_tipos`](#parados_tipos) — Tipo de daño de una unidad parada y sus días estándar de reparación (para calcular el atraso).
- [`parametros_actas`](#parametros_actas) — Alertas de actas: horas de plazo para hacer el acta, días sin acta y cuántos días de OT se revisan.
- [`parametros_preventivos`](#parametros_preventivos) — Parámetros del pronóstico: ventana para el promedio de km/día, tope (bajo uso) y aviso de próximo.
- [`perdidas_insumos`](#perdidas_insumos) — Registro de pérdida de insumos por unidad y chofer.
- [`piezas_entre_unidades`](#piezas_entre_unidades) — Piezas que se sacan de una unidad (normalmente parada) para reparar otra. Queda pendiente reponerla en la unidad de origen.
- [`planes_mantenimiento`](#planes_mantenimiento) — Planes (recetas) de mantenimiento preventivo: cada intervalo de km tiene sus tareas.
- [`planes_mantenimiento_tareas`](#planes_mantenimiento_tareas) — Tareas de cada plan preventivo, con lo que toca en cada intervalo y el trabajo del tempario que les corresponde.
- [`planes_preventivos`](#planes_preventivos) — Plan semanal de cambios (vencidos y próximos de la semana) guardado el lunes.
- [`proveedor_invitaciones`](#proveedor_invitaciones) — Pedido de cotización a un proveedor (de una solicitud de compra o de un trabajo de tercero de la OT), con su cotización, avance y factura subida por el proveedor.
- [`proveedor_proformas`](#proveedor_proformas) — Proformas que el proveedor envía por su cuenta desde el portal; compras las vincula a una solicitud o a un trabajo de tercero.
- [`proveedores`](#proveedores) — Proveedores de repuestos y talleres externos (terceros).
- [`recorrido_hunter`](#recorrido_hunter) — Km recorridos por día y por móvil, del reporte de odómetro de Hunter. Clave del móvil como en el kardex (DP37, DC1…).
- [`registros_horas`](#registros_horas) — Horas trabajadas por técnico. Base de la productividad.
- [`repuestos`](#repuestos) — Catálogo de repuestos importado desde Excel del otro sistema.
- [`repuestos_linea`](#repuestos_linea) — Repuestos e insumos usados. Sin montos.
- [`rescate_bitacora`](#rescate_bitacora) — Bitácora del rescate que escribe el técnico: salida, llegada, diagnóstico, trabajo, solución, remolque, regreso.
- [`rescate_repuestos`](#rescate_repuestos) — Repuestos que bodega despacha al rescate. Al liquidar: lo usado queda como costo de la unidad y lo no usado vuelve al kardex.
- [`rescate_tecnicos`](#rescate_tecnicos) — Técnicos asignados al rescate y sus horas reales (no suman a la producción estándar).
- [`rescates`](#rescates) — Orden de rescate de una unidad en ruta (RC-año-número): técnicos asignados, bitácora, repuestos llevados y liquidación.
- [`respaldos`](#respaldos) — Historial de respaldos semanales y manuales.
- [`retenciones_config`](#retenciones_config) — Porcentajes de retención en la fuente (renta, sobre la base) y de IVA (sobre el IVA) por tipo de proveedor y concepto. VALIDAR CON CONTABILIDAD.
- [`saldo_inicial`](#saldo_inicial) — Conteo oficial del 1 de agosto de 2026: línea base del control. Bloqueado; solo lo escribe la importación.
- [`sid_config`](#sid_config) — Conexión con SID (073): activo, desde qué fecha entran turnos y resultado de la última consulta.
- [`sid_eventos`](#sid_eventos) — Cola de avisos del taller a SID (073): vincular, aprobar, rechazar, iniciar, fase, finalizar. Cloudflare (/api/sid) los manda en orden por turno; los errores se reintentan (hasta 8 veces).
- [`sid_turnos`](#sid_turnos) — Solicitudes de flota (073): turnos del sistema SID (inspección visual reprobada, coordinador). nuevo → programado (SID avisa al chofer) o rechazado → en_ot (OT abierta con las fallas en Solicitud del chofer) → cerrado al entregar.
- [`sistemas`](#sistemas) — Sistemas o componentes de cada taller. Cada uno es una cápsula en los ambientes Mecánica y Soldadura.
- [`sistemas_preventivos`](#sistemas_preventivos) — Sistemas del registro de componentes y pronóstico del kardex, con sus intervalos. Son los “intervalos preventivos” de Parámetros.
- [`soldadura_articulos`](#soldadura_articulos) — 101: artículos del kardex de la bodega de soldadura, con códigos propios. articulo_matriz_id = su par en el kardex de bodega matriz (para transferencias y devoluciones).
- [`soldadura_movimientos`](#soldadura_movimientos) — 101: kardex de la bodega de soldadura. Entradas: saldo inicial, transferencia de bodega matriz, compra, ingreso manual, ajuste, devolución desde una OT. Salidas: despacho a OT, consumo general, devolución a bodega matriz o al proveedor, ajuste.
- [`tablero_costo_km`](#tablero_costo_km) — Datos del tablero Costo de mantenimiento vs km (JSON comprimido con gzip, en base64). Solo el maestro, por costo_km_leer y costo_km_guardar.
- [`tarifas_tecnico`](#tarifas_tecnico) — Tarifa interna por hora de cada técnico, con su fecha de vigencia. Solo la ve quien tiene el permiso ver_costos.
- [`tecnicos`](#tecnicos) — Personal que ejecuta trabajos, con o sin usuario propio.
- [`tecnicos_nomina`](#tecnicos_nomina) — Esquema de pago variable de cada técnico (solo el maestro lo ve): base, bonos por piso, incentivo nocturno.
- [`tipos_vehiculo`](#tipos_vehiculo) — Cabezal, plataforma, recolector, montacargas.
- [`turnos`](#turnos) — Turnos de trabajo: hora de inicio y fin (si termina antes de empezar, cruza la medianoche), descanso y días de la semana (1 = lunes … 7 = domingo).
- [`usuarios`](#usuarios) — Personas que ingresan al sistema (unas 15).
- [`vehiculos`](#vehiculos) — La flota.
- [`ventas_cotizacion_ediciones`](#ventas_cotizacion_ediciones) — Historial de ediciones que hizo el maestro a cotizaciones de venta ya enviadas o aceptadas.
- [`ventas_cotizacion_lineas`](#ventas_cotizacion_lineas) — Líneas: repuesto del kardex, trabajo del catálogo (horas × costo hora) o línea libre. El costo queda fijo al cotizar.
- [`ventas_cotizaciones`](#ventas_cotizaciones) — Cotizaciones de servicios de mantenimiento a clientes externos. borrador → (si hay descuento) por_aprobar → enviada → aceptada / rechazada → facturada (en Alpwin).
- [`ventas_tarifa_margenes`](#ventas_tarifa_margenes) — Margen propio de una línea en una tarifa. Vacío = el margen general de la línea.
- [`ventas_tarifas`](#ventas_tarifas) — Tarifas de venta por tipo de cliente: precio de la hora de mano de obra (ya con ganancia) y márgenes propios por línea.

## actas_alertas

Alertas de actas faltantes. Se crean y se resuelven solas (revisar_alertas_actas); nunca se borran.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `referencia` | text | sí |  |
| `detalle` | text | no |  |
| `desde` | timestamptz | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `creada_en` | timestamptz | sí |  |
| `resuelta_en` | timestamptz | no |  |

## actas_ediciones

Cada corrección de un acta de entrega o recepción: quién, cuándo, por qué (observación) y los datos antes y después.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `acta_id` | uuid | sí |  |
| `observacion` | text | sí |  |
| `antes` | jsonb | sí |  |
| `despues` | jsonb | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## actas_entrega

Acta de entrega: la empresa entrega (asigna) el vehículo a un conductor. Documento independiente.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `numero` | text | sí | AE-2026-00001. |
| `id_local` | uuid | no | Identificador generado en la tablet; evita duplicados al sincronizar sin conexión. |
| `vehiculo_id` | uuid | sí | Vehículo. |
| `fecha_hora` | timestamptz | sí | Fecha y hora de la entrega. |
| `lectura` | numeric(10,1) | sí | Km u horómetro al entregar. |
| `combustible` | text | sí | E / 1/4 / 1/2 / 3/4 / F. |
| `conductor_id` | uuid | sí | Conductor que recibe el vehículo (queda asignado a él). |
| `entregado_por` | uuid | sí | Responsable de la empresa que entrega el vehículo. |
| `motivo` | text | sí | asignacion / cambio_conductor / reemplazo_temporal / salida_taller / otro. |
| `observaciones` | text | no | Observaciones de la entrega. |
| `firma_conductor_id` | uuid | no | PNG de la firma del conductor que recibe. |
| `firma_entrega_id` | uuid | no | PNG de la firma del responsable que entrega. |
| `estado` | text | sí | borrador / firmada. La anulación va en la columna anulado. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `firma_conductor_png` | text | no | Firma del chofer (imagen PNG en data URL). |
| `firma_responsable_png` | text | no | Firma de quien entrega por la empresa (imagen PNG en data URL). |
| `proximo_aceite_motor` | numeric(12,1) | no | Km (u horas) del próximo cambio de aceite de motor, anotado en el acta (opcional). |
| `proximo_aceite_caja` | numeric(12,1) | no | Km (u horas) del próximo cambio de aceite de caja y corona, anotado en el acta (opcional). |

## actas_novedades

Diferencias de la recepción frente a la última entrega: accesorios perdidos o dañados (descuento al chofer), daños nuevos y llantas que empeoraron (pasan como hallazgos a la OT).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `acta_recepcion_id` | uuid | sí |  |
| `acta_entrega_id` | uuid | no |  |
| `vehiculo_id` | uuid | sí |  |
| `conductor_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `item_checklist_id` | uuid | no |  |
| `posicion` | text | no |  |
| `descripcion` | text | sí |  |
| `antes` | text | no |  |
| `ahora` | text | no |  |
| `valor` | numeric(10,2) | no |  |
| `descuento` | text | sí | Accesorios: pendiente → aplicado (se descontó) o justificado (no se descuenta). Daños y llantas: no_aplica. |
| `comentario_descuento` | text | no |  |
| `resuelto_por` | uuid | no |  |
| `resuelto_en` | timestamptz | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `hallazgo_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## actas_recepcion

Acta de recepción: la empresa recibe el vehículo de un conductor (cambio de conductor, vacaciones, fin de relación, ingreso a taller…). Documento independiente.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `numero` | text | sí | AR-2026-00001. |
| `id_local` | uuid | no | Identificador generado en la tablet; evita duplicados al sincronizar sin conexión. |
| `vehiculo_id` | uuid | sí | Vehículo. |
| `conductor_id` | uuid | sí | Conductor que devuelve (entrega) el vehículo a la empresa. |
| `recibido_por` | uuid | sí | Responsable de la empresa que recibe el vehículo. |
| `fecha_hora` | timestamptz | sí | Automática al iniciar. |
| `lectura` | numeric(10,1) | sí | Km u horómetro al recibir. |
| `lectura_hunter` | numeric(10,1) | no | Km estimado por Hunter en ese momento (referencia). |
| `combustible` | text | sí | E / 1/4 / 1/2 / 3/4 / F. |
| `motivo` | text | sí | cambio_conductor / vacaciones_permiso / fin_relacion / ingreso_taller / siniestro / otro. |
| `observaciones` | text | no | Novedades que reporta el conductor y observaciones de quien recibe. |
| `firma_conductor_id` | uuid | no | PNG de la firma. |
| `firma_recibe_id` | uuid | no | PNG de la firma. |
| `estado` | text | sí | borrador / firmada. La anulación va en la columna anulado. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `firma_conductor_png` | text | no | Firma del chofer (imagen PNG en data URL). |
| `firma_responsable_png` | text | no | Firma de quien recibe por la empresa (imagen PNG en data URL). |
| `acta_entrega_ref_id` | uuid | no | Última acta de entrega de la unidad con la que se comparó esta recepción. |
| `orden_trabajo_id` | uuid | no | OT a la que pasaron los daños y llantas nuevos como hallazgos. |
| `proximo_aceite_motor` | numeric(12,1) | no | Km (u horas) del próximo cambio de aceite de motor, anotado en el acta (opcional). |
| `proximo_aceite_caja` | numeric(12,1) | no | Km (u horas) del próximo cambio de aceite de caja y corona, anotado en el acta (opcional). |

## archivos

Índice de firmas y fotos. La imagen vive en Google Drive (carpeta "Fotos Taller Distrilogico") o en Cloudflare R2; aquí queda la ruta, el registro al que pertenece y quién la subió.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `tipo` | text | sí | firma / proforma. |
| `categoria` | text | sí | firma_conductor / firma_recibe / firma_entrega / proforma. |
| `ruta` | text | sí | módulo/año/mes/documento/categoría/archivo.jpg (ej. ot/2026/11/OT-2026-00001/recepcion/….jpg). |
| `tipo_mime` | text | sí | image/png, image/webp, application/pdf. |
| `bytes` | integer | no | Tamaño. |
| `tabla_origen` | text | sí | Tabla dueña del archivo. |
| `registro_origen_id` | uuid | sí | Registro dueño del archivo. |
| `firmado_en` | timestamptz | sí | Fecha y hora de la firma o de la carga. |
| `usuario_id` | uuid | no | Usuario que registró. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## areas_taller

Áreas que ejecutan trabajos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Mecánico, Soldadura (internas); Lavadora, Talleres externos (externas). |
| `es_externo` | boolean | sí | Sí = el trabajo lo hace un proveedor. |
| `requiere_cotizacion` | boolean | sí | Sí = se pide cotización antes de enviar (Talleres externos). No en Lavadora. |
| `orden` | integer | sí | Orden en listas. |
| `activo` | boolean | sí | Visible en listas. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## articulos

Artículos de bodega (kardex). CONTABLE = tiene código en el sistema contable y costo; EXTRACONTABLE = solo control físico.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no | Identificador del artículo en el kardex anterior (I00001…). Sirve para volver a importar sin duplicar. |
| `codigo` | text | no |  |
| `nombre` | text | sí |  |
| `tipo` | text | sí |  |
| `maximo` | numeric(14,3) | no |  |
| `minimo` | numeric(14,3) | no |  |
| `ubicacion` | text | no |  |
| `subcentro` | text | no |  |
| `origen` | text | no |  |
| `fecha_creacion` | date | no |  |
| `kardex_registro` | text | no |  |
| `kardex_modificado` | timestamptz | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `linea_venta_id` | uuid | no | Línea de venta del artículo (define su margen). Vacío = se asigna por palabras del nombre o Repuestos. |
| `inhabilitado` | boolean | sí | Código inhabilitado (051): se ve en rojo; no recibe movimientos nuevos ni se pide en compras (los ajustes sí). No se borra. |
| `inhabilitado_motivo` | text | no |  |
| `inhabilitado_por` | uuid | no |  |
| `inhabilitado_en` | timestamptz | no |  |

## articulos_costos

Costo unitario (promedio del sistema contable) de cada artículo. Solo lo ven quienes tienen el permiso Ver costos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `articulo_id` | uuid | sí |  |
| `costo` | numeric | sí |  |
| `costo_excel` | numeric | no |  |
| `costo_fuente` | text | no |  |
| `costo_revisar` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## asistencia

Asistencia diaria por técnico. horas_presentes = horas del turno o de entrada/salida, menos el descuento por atraso o permiso.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `tecnico_id` | uuid | sí |  |
| `estado` | text | sí |  |
| `turno_id` | uuid | no |  |
| `hora_entrada` | time without time zone | no |  |
| `hora_salida` | time without time zone | no |  |
| `horas_descuento` | numeric(5,2) | sí |  |
| `horas_presentes` | numeric(5,2) | sí |  |
| `feriado` | boolean | sí |  |
| `comentario` | text | no |  |
| `supervisor_reemplazo` | boolean | sí | 133: ese día cubrió al supervisor (cuenta al 100 % si un supervisor titular está libre). |
| `reemplazo_autorizado` | boolean | sí | 133: el maestro autorizó el reemplazo aunque no conste libre un supervisor titular (días cargados por pedido del dueño). |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ausencias

Vacaciones, días libres, permisos y licencias médicas: solicitados por el técnico (pendientes) o registrados por el supervisor (aprobados). Días calendario.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tecnico_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `desde` | date | sí |  |
| `hasta` | date | sí |  |
| `dias` | numeric(6,2) | sí |  |
| `motivo` | text | no |  |
| `estado` | text | sí |  |
| `origen` | text | sí |  |
| `resuelto_por` | uuid | no |  |
| `resuelto_en` | timestamptz | no |  |
| `comentario_resolucion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## bitacora_auditoria

Registro inalterable de quién hizo qué y cuándo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `tabla` | text | sí | Tabla afectada. |
| `registro_id` | uuid | no | Registro afectado. |
| `accion` | text | sí | crear / modificar / anular / cambio_estado / aprobar / exportar. |
| `datos_antes` | jsonb | no | Valores antes del cambio. |
| `datos_despues` | jsonb | no | Valores después del cambio. |
| `usuario_id` | uuid | no | Quién lo hizo. |
| `fecha_hora` | timestamptz | sí | Cuándo. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## bodega_controlistas

Repuestos e insumos que llevan los controlistas para atender unidades fuera del taller: transferencia desde bodega principal (sale del kardex), uso en una unidad (y su OT si tiene) y devolución (vuelve al kardex).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `tipo` | text | sí |  |
| `articulo_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `costo_unitario` | numeric(14,4) | sí |  |
| `vehiculo_id` | uuid | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `lugar` | text | no | Dónde se atendió la unidad (patio, ruta, cliente…). |
| `movimiento_id` | uuid | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## bodega_soldadura

Bodega del taller de soldadura: transferencias desde la bodega principal (salen del kardex), consumos (por OT o generales) y devoluciones (vuelven al kardex).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `tipo` | text | sí | transferencia (entra desde bodega principal) / consumo (lo usó soldadura) / devolucion (vuelve a bodega principal). |
| `articulo_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `costo_unitario` | numeric(14,4) | sí | Costo del kardex al momento del movimiento (solo artículos CONTABLE). |
| `orden_trabajo_id` | uuid | no | Consumo para una OT: suma al costo de la OT. Vacío = consumo general del taller. |
| `trabajo_id` | uuid | no |  |
| `tecnico_id` | uuid | no |  |
| `movimiento_id` | uuid | no | Salida (transferencia) o entrada (devolución) en el kardex de la bodega principal. |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## caja_gastos

Gastos pagados con caja chica, con su comprobante. Si es un repuesto o insumo (articulo_id), entra al kardex y después bodega lo despacha.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `caja_id` | uuid | sí |  |
| `numero` | text | no | GC-2026-00001. |
| `fecha` | date | sí |  |
| `categoria` | text | sí | Categoría (lista categoria_caja_chica: repuestos menores, insumos, rescates, movilización…). |
| `descripcion` | text | sí |  |
| `proveedor` | text | no |  |
| `ruc` | text | no |  |
| `comprobante_tipo` | text | sí | factura / nota_venta / recibo / otro. |
| `comprobante_numero` | text | no |  |
| `factura_xml` | text | no | XML de la factura electrónica del SRI, si se cargó. |
| `clave_acceso` | text | no |  |
| `subtotal` | numeric(10,2) | no |  |
| `iva` | numeric(10,2) | sí |  |
| `total` | numeric(10,2) | sí |  |
| `vale_id` | uuid | no | Si el gasto lo hizo alguien con un vale: es parte de su rendición de cuentas. |
| `vehiculo_id` | uuid | no | Unidad a la que se carga el costo (también por la OT o el rescate). |
| `orden_trabajo_id` | uuid | no |  |
| `rescate_id` | uuid | no |  |
| `articulo_id` | uuid | no | Repuesto o insumo comprado: entra al kardex (movimiento_id) y después bodega lo despacha. |
| `cantidad` | numeric(14,3) | no |  |
| `movimiento_id` | uuid | no | Entrada al kardex (origen caja). |
| `estado` | text | sí | registrado (dentro del tope) / por_aprobar (pasa el tope) / aprobado / rechazado (no se repone: el responsable lo justifica o devuelve). |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `comentario_aprobacion` | text | no |  |
| `reposicion_id` | uuid | no | Reposición (liquidación) en la que se incluyó. |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## caja_reposiciones

Liquidación de caja chica: gastos justificados que aprueba el maestro y contabilidad repone (comprobante).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `caja_id` | uuid | sí |  |
| `numero` | text | no | RP-2026-00001. |
| `fecha` | date | sí |  |
| `total` | numeric(10,2) | sí |  |
| `estado` | text | sí | por_aprobar (maestro) → aprobada → repuesta (llegó el dinero). |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `comprobante` | text | no | Número del egreso o transferencia con que se repuso la caja. |
| `repuesta_en` | timestamptz | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## caja_vales

Efectivo entregado a un técnico o chofer para comprar algo; rinde cuentas con los comprobantes (gastos) y el vuelto.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `caja_id` | uuid | sí |  |
| `numero` | text | no | VC-2026-00001. |
| `fecha` | date | sí |  |
| `tecnico_id` | uuid | no |  |
| `conductor_id` | uuid | no |  |
| `entregado_a` | text | sí |  |
| `monto` | numeric(10,2) | sí | Efectivo entregado. |
| `motivo` | text | sí |  |
| `vehiculo_id` | uuid | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `rescate_id` | uuid | no |  |
| `estado` | text | sí |  |
| `vuelto` | numeric(10,2) | no | Efectivo devuelto al rendir; comprobantes + vuelto = monto. |
| `liquidado_en` | timestamptz | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## cajas_chicas

Caja chica: fondo fijo, tope por gasto (lo que pase queda por aprobar del maestro) y responsable.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `monto_fondo` | numeric(10,2) | sí | Monto fijo de la caja (la reposición la devuelve a este valor). |
| `tope_gasto` | numeric(10,2) | sí | Valor máximo por gasto sin aprobación; más que esto lo aprueba el maestro. |
| `custodio_id` | uuid | no | Responsable de la caja. |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## cambios_componentes

Cambios de componentes registrados a mano o confirmados desde el kardex (aceite, caja, embrague, frenos, llantas, radiador, inyección, baterías). DESCARTADO = despacho que no era cambio.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `movil` | text | sí |  |
| `sistema` | text | sí |  |
| `fecha` | date | no |  |
| `km` | numeric(14,3) | no |  |
| `detalle` | text | no |  |
| `nota` | text | no |  |
| `origen` | text | sí |  |
| `estado` | text | no |  |
| `movimientos` | uuid[] | sí |  |
| `kardex_registro` | text | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## cartera_documentos

Cartera por pagar del taller: facturas de proveedores (de compras y terceros de OT, o manuales con XML), con retención, vencimiento, criticidad y plan de pagos. El pago lo hace otro departamento: aquí se planifica y se registra.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `proveedor_id` | uuid | sí |  |
| `origen` | text | sí |  |
| `origen_id` | uuid | no |  |
| `referencia` | text | no |  |
| `numero_factura` | text | sí |  |
| `clave_acceso` | text | no |  |
| `fecha_emision` | date | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `iva` | numeric(12,2) | sí |  |
| `total` | numeric(12,2) | sí |  |
| `concepto` | text | sí |  |
| `ret_renta_pct` | numeric(5,2) | sí |  |
| `ret_iva_pct` | numeric(5,2) | sí |  |
| `ret_renta` | numeric(12,2) | sí |  |
| `ret_iva` | numeric(12,2) | sí |  |
| `valor_pagar` | numeric(12,2) | sí | Total − retención de renta − retención de IVA. |
| `dias_credito` | integer | sí |  |
| `vencimiento` | date | sí |  |
| `criticidad` | text | sí |  |
| `estado` | text | sí | por_gestionar (sin OC o en revisión de compras) → pendiente (por pagar) → programada (en un plan de pagos) → pagada. |
| `fecha_programada` | date | no |  |
| `plan_id` | uuid | no |  |
| `pago_fecha` | date | no |  |
| `pago_referencia` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `oc_numero` | text | no | OC de Alpwin. Sin OC la factura queda en pendiente de gestión. |
| `invitacion_id` | uuid | no | Factura subida por el proveedor en su portal (adjuntos en facturas_adjuntos). |

## cartera_planes

Plan de pagos semanal: facturas programadas para pagar en la semana; lo aprueba el maestro o el gerente.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `semana_desde` | date | sí |  |
| `semana_hasta` | date | sí |  |
| `estado` | text | sí |  |
| `total` | numeric(12,2) | sí |  |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## categorias_gasto

Clasificación de cada trabajo (sin montos), para contar trabajos por categoría.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Mantenimiento Preventivo, Mantenimiento Correctivo, Insumos, Llantas, Otros. |
| `grupo` | text | sí | Mantenimiento / Insumos / Llantas / Otros. |
| `orden` | integer | sí | Orden en reportes. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## centros_costo

Centros de costo a los que se carga el gasto de los vehículos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | Código contable, ej. MNTOPL3RAS. |
| `nombre` | text | sí | Nombre descriptivo. |
| `costo_por_km` | boolean | sí | Sí = sus vehículos entran al reporte de costo por km de mecánica. |
| `es_clientes` | boolean | sí | Sí = centro de las unidades rentadas a clientes (se concilia y cobra). |
| `activo` | boolean | sí | No = ya no se usa. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## chat_lecturas

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `usuario_id` | uuid | sí |  |
| `canal` | text | sí |  |
| `leido_hasta` | timestamptz | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## chat_mensajes

Chat interno. canal = general (todos) o dm:<usuario1>:<usuario2> (conversación entre dos). Los mensajes no se borran: se anulan.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `canal` | text | sí |  |
| `autor_id` | uuid | sí |  |
| `texto` | text | sí |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## checklist_entrega

Resultado de cada ítem del checklist en el acta de entrega.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `acta_entrega_id` | uuid | sí | Acta. |
| `item_checklist_id` | uuid | sí | Ítem. |
| `resultado` | text | sí | ok / falta / danado. |
| `observacion` | text | no | Obligatoria si no es ok. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## checklist_recepcion

Resultado de cada ítem del checklist en el acta de recepción.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `acta_recepcion_id` | uuid | sí | Acta. |
| `item_checklist_id` | uuid | sí | Ítem. |
| `resultado` | text | sí | ok / falta / danado. |
| `observacion` | text | no | Obligatoria si no es ok. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## clave_aprobacion

Clave de aprobación de ajustes del kardex, cifrada. Nadie la puede leer; se fija y se verifica con funciones.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `clave_cifrada` | text | sí | Clave cifrada con bcrypt (pgcrypto). |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## clientes

Clientes a quienes se renta unidades o se atiende en el taller; se les factura cada cierto tiempo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Razón social o nombre. |
| `ruc` | text | no | RUC o cédula. |
| `contacto` | text | no | Persona de contacto. |
| `telefono` | text | no | Teléfono de contacto. |
| `correo` | text | no | Correo para enviar la conciliación. |
| `observaciones` | text | no | Notas libres. |
| `activo` | boolean | sí | No = ya no se atiende. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `tipo` | text | sí | empresa (ej. renta de unidades) / particular (persona natural). |
| `direccion` | text | no |  |
| `tarifa_id` | uuid | no | Tarifa de venta (tipo de cliente). Vacío = la tarifa por defecto. |

## comentarios_ot

Segmento 8: observaciones de los técnicos asignados a la OT. No se editan ni se borran.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `usuario_id` | uuid | no | Autor. |
| `fecha_hora` | timestamptz | sí | Cuándo. |
| `texto` | text | sí | Comentario. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `tecnico_id` | uuid | no | Técnico que escribió (se pone solo con su código). |

## complejidades

Multiplicadores de complejidad del tiempo estándar.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | leve / moderado / grave. |
| `nombre` | text | sí | Nombre visible. |
| `multiplicador` | numeric(4,2) | sí | Factor que multiplica las horas estándar (ej. 0,8 / 1,0 / 1,4). |
| `orden` | integer | sí | Orden en la pantalla. |
| `activo` | boolean | sí | No = no se ofrece. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## componentes_ficha

Qué se registra en la ficha técnica (aceites, filtros…). sistema = con qué mantenimiento preventivo se cambia.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `tipo` | text | sí |  |
| `unidad` | text | sí |  |
| `sistema` | text | no |  |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## compras

Solicitudes de compra de bodega con hasta 3 proveedores y precios.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `fecha_solicitud` | date | no |  |
| `rubro` | text | sí |  |
| `cantidad` | numeric(14,3) | no |  |
| `destino` | text | no |  |
| `solicitante` | text | no |  |
| `obs_bodega` | text | no |  |
| `proveedor1` | text | no |  |
| `precio1` | numeric | no |  |
| `proveedor2` | text | no |  |
| `precio2` | numeric | no |  |
| `proveedor3` | text | no |  |
| `precio3` | numeric | no |  |
| `estado` | text | sí |  |
| `fecha_recibido` | date | no |  |
| `observacion` | text | no |  |
| `costo_aprox` | numeric | no |  |
| `gasto_aprox` | numeric | no |  |
| `kardex_registro` | text | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## compras_cotizacion_items

Precio unitario de cada línea en cada cotización (cuadro comparativo).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `cotizacion_id` | uuid | sí |  |
| `linea_id` | uuid | sí |  |
| `precio_unitario` | numeric(14,4) | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## compras_cotizaciones

Cotización de un proveedor; el total sale de los precios por línea más IVA.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `solicitud_id` | uuid | sí |  |
| `proveedor_id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `referencia` | text | no |  |
| `plazo_entrega_dias` | integer | no |  |
| `validez_dias` | integer | no |  |
| `iva_pct` | numeric(5,2) | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `total` | numeric(12,2) | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `origen` | text | sí |  |

## compras_devoluciones

Lo que se devuelve al proveedor (fallado, equivocado, sobrante…). reposicion = el proveedor lo vuelve a entregar (la línea queda pendiente otra vez); nota_credito = se descuenta del pago con la nota de crédito del proveedor. Si había entrado al kardex, sale del kardex.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `solicitud_id` | uuid | sí |  |
| `linea_id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `motivo` | text | sí |  |
| `tipo` | text | sí |  |
| `documento` | text | no |  |
| `valor` | numeric(12,2) | sí |  |
| `movimiento_id` | uuid | no |  |
| `nota_credito_numero` | text | no |  |
| `nota_credito_fecha` | date | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `soldadura_movimiento_id` | uuid | no |  |

## compras_lineas

Qué se compra: artículo del kardex (entra solo a bodega al recibir) o descripción libre (servicios, herramientas, EPP…).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `solicitud_id` | uuid | sí |  |
| `numero_linea` | integer | sí |  |
| `articulo_id` | uuid | no |  |
| `descripcion` | text | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `unidad` | text | sí | Medida de lo que se pide: UND (unidades), LT (litros) o GL (galones). Desde el 050; líneas anteriores pueden tener otra. |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `cantidad_cancelada` | numeric(14,3) | sí | Lo que el proveedor ya no va a entregar (se cerró lo pendiente con motivo). |
| `cancelado_motivo` | text | no |  |
| `tipo` | text | no | Tipo de lo que se compra en esta línea (repuesto, insumo, herramienta, epp, servicio, reparacion, otro). Si viene vacío toma el de la solicitud. |
| `vehiculo_id` | uuid | no | Para qué unidad (vehículo) es esta línea. En compras de una OT, la unidad de la OT. |
| `soldadura_articulo_id` | uuid | no | 101: artículo del kardex de soldadura (compras con bodega_destino = soldadura). |

## compras_recepcion_items

Cantidad recibida por línea y la entrada del kardex que generó.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `recepcion_id` | uuid | sí |  |
| `linea_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `movimiento_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `soldadura_movimiento_id` | uuid | no |  |

## compras_recepciones

Recepciones (totales o parciales) con su factura o guía y el E2 de bodega.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `solicitud_id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `documento` | text | no |  |
| `e2` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `ingreso_manual` | boolean | sí | true = la mercadería ya se había ingresado a mano al kardex (Movimientos); esta recepción solo cierra la SC y no crea entradas. |

## compras_solicitudes

Solicitudes de compra (SC): desde la OT, desde bodega o manual. Estados: solicitado → cotizando → por_aprobar → aprobado → ordenado (OC de Alpwin) → recibido_parcial → recibido → facturado.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `fecha` | date | sí |  |
| `origen` | text | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `vehiculo_id` | uuid | no |  |
| `taller` | text | no |  |
| `tipo` | text | sí | repuesto / insumo / herramienta / epp / servicio / reparacion (se envía un repuesto a reparar y vuelve al kardex) / otro. |
| `prioridad` | text | sí |  |
| `justificacion` | text | no |  |
| `estado` | text | sí |  |
| `cotizacion_id` | uuid | no |  |
| `monto_aprobado` | numeric(12,2) | no |  |
| `propuesto_por` | uuid | no |  |
| `propuesto_en` | timestamptz | no |  |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `aprobado_nivel` | text | no | compras (hasta limite_aprobacion_compras) / maestro (por encima del límite). |
| `comentario_aprobacion` | text | no |  |
| `oc_numero` | text | no | Número de la orden de compra emitida en Alpwin. |
| `oc_fecha` | date | no |  |
| `fecha_entrega_estimada` | date | no |  |
| `factura_numero` | text | no |  |
| `factura_fecha` | date | no |  |
| `factura_valor` | numeric(12,2) | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `envio_fecha` | date | no | Reparación: fecha en que el repuesto salió hacia el proveedor. |
| `envio_guia` | text | no | Reparación: guía o documento de salida. |
| `envio_proveedor_id` | uuid | no |  |
| `factura_xml` | text | no | XML de la factura electrónica (SRI) cargado en el sistema. |
| `factura_ruc` | text | no |  |
| `factura_clave_acceso` | text | no | Clave de acceso de la factura electrónica. |
| `proveedor_id` | uuid | no | Proveedor elegido al pedir (en reparaciones: a quién se manda la pieza). Se propone al cotizar. |
| `solicitud_origen_id` | uuid | no | Si se dividió al elegir proveedores por línea: la solicitud de la que salió. |
| `bodega_destino` | text | sí | 101: bodega que recibe lo comprado: matriz (kardex principal) o soldadura (kardex de soldadura). |

## choferes_nuevos

103: choferes nuevos por contratación (módulo RRHH). Etapas: postulante → entrevista → prueba_manejo → documentos → induccion → listo → asignado (lo pone el acta de entrega) | descartado (con motivo). documentos = {"Cédula": true, …} según la lista documento_chofer_nuevo. vehiculo_reservado_id = unidad separada para su ingreso.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `cedula` | text | sí |  |
| `nombres` | text | sí |  |
| `apellidos` | text | no |  |
| `telefono` | text | no |  |
| `correo` | text | no |  |
| `ciudad` | text | no |  |
| `fuente` | text | no |  |
| `referido_por` | text | no |  |
| `tipo_licencia` | text | no |  |
| `licencia_vence` | date | no |  |
| `experiencia_anios` | numeric(4,1) | no |  |
| `etapa` | text | sí |  |
| `etapa_en` | timestamptz | sí |  |
| `entrevista_fecha` | timestamptz | no |  |
| `entrevista_resultado` | text | no |  |
| `entrevista_nota` | text | no |  |
| `prueba_fecha` | timestamptz | no |  |
| `prueba_resultado` | text | no |  |
| `prueba_nota` | text | no |  |
| `documentos` | jsonb | sí |  |
| `induccion_fecha` | timestamptz | no |  |
| `induccion_ok` | boolean | sí |  |
| `fecha_ingreso` | date | no |  |
| `vehiculo_reservado_id` | uuid | no |  |
| `conductor_id` | uuid | no |  |
| `vehiculo_asignado_id` | uuid | no |  |
| `acta_entrega_id` | uuid | no |  |
| `asignado_en` | timestamptz | no |  |
| `descartado_motivo` | text | no |  |
| `observaciones` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## conductores

Conductores que entregan y reciben vehículos (sin usuario).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `cedula` | text | sí | Cédula. |
| `nombres` | text | sí | Nombres. |
| `apellidos` | text | sí | Apellidos. |
| `telefono` | text | no | Celular para enviar el acta por WhatsApp. |
| `correo` | text | no | Opcional. |
| `tipo_licencia` | text | no | C, D, E… |
| `licencia_vence` | date | no | Vencimiento de la licencia. |
| `activo` | boolean | sí | Disponible. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `externo_id` | integer | no |  |
| `telefono_wa` | text | no | Número para WhatsApp con código de país (ej. 5939…), del sistema de flota. |
| `sincronizado_en` | timestamptz | no |  |

## configuracion

Parámetros ajustables sin tocar el programa.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `clave` | text | sí | Nombre del parámetro: limite_aprobacion_jefe, tolerancia_factura_pct, iva_pct, umbral_labrado_mm, dias_max_llanta, diferencia_max_hunter_km. |
| `valor` | text | sí | Valor actual, por ejemplo 300, 10, 15, 4, 365, 500. |
| `tipo_dato` | text | sí | numero / texto / si_no. Sirve para validar al editar. |
| `descripcion` | text | no | Explicación para el administrador. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## configuraciones_ejes

Distribución de ejes y llantas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Ej.: Cabezal 6x4, Plataforma 4x2, Recolector 6x4. |
| `numero_ejes` | integer | sí | Cantidad de ejes. |
| `numero_llantas` | integer | sí | Llantas montadas, sin contar el repuesto. |
| `descripcion` | text | no | Notas. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## contadores_documento

Lleva la numeración correlativa por tipo y año.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `tipo_documento` | text | sí | AR, AE, OT o SC. |
| `anio` | integer | sí | Año del contador (2026). |
| `ultimo_numero` | integer | sí | Último número usado. El siguiente sale de sumar 1 de forma segura, sin saltos ni repetidos. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## cuadrilla_recorrido_unidades

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `recorrido_id` | uuid | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `orden` | integer | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## cuadrilla_recorridos

Recorrido de la cuadrilla de controlistas para revisar en sitio las unidades sin chofer y no paradas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `lugar` | text | no |  |
| `integrantes` | text | no |  |
| `observacion` | text | no |  |
| `estado` | text | sí |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## cuadrilla_revisiones

Revisión en sitio (la misma del acta: accesorios, llantas, daños). Lista → la unidad queda Disponible para asignación; No apta → entra a la tabla de parados.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_local` | uuid | no |  |
| `recorrido_id` | uuid | no |  |
| `vehiculo_id` | uuid | sí |  |
| `fecha_hora` | timestamptz | sí |  |
| `lugar` | text | no |  |
| `lectura` | numeric(10,1) | no |  |
| `combustible` | text | no |  |
| `checklist` | jsonb | sí |  |
| `llantas` | jsonb | sí |  |
| `danos` | jsonb | sí |  |
| `resultado` | text | sí | lista (para asignación) / observaciones (se puede asignar, con novedades) / no_apta (entra a parados). |
| `observacion` | text | no |  |
| `parado_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## danos_vehiculo

Marcas del diagrama de daños registradas en un acta de entrega o de recepción.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `vehiculo_id` | uuid | sí | Vehículo. |
| `acta_recepcion_id` | uuid | no | Acta de recepción donde se registró (si aplica). |
| `acta_entrega_id` | uuid | no | Acta de entrega donde se registró (si aplica). |
| `numero_marca` | integer | sí | N.º visible en el dibujo. |
| `vista` | text | sí | frontal / posterior / izquierda / derecha. |
| `posicion_x` | numeric(5,4) | sí | Horizontal de 0 a 1 (independiente del tamaño de pantalla). |
| `posicion_y` | numeric(5,4) | sí | Vertical de 0 a 1. |
| `tipo_dano` | text | sí | golpe / rayon / rotura / oxidacion / otro. |
| `descripcion` | text | no | Detalle escrito del daño. |
| `situacion` | text | sí | registrado / reparado. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `orden_trabajo_id` | uuid | no | OT en la que se marcó el daño (recepción). |

## elementos

Elementos de cada sistema/cápsula (ej. Compuertas → bisagra).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `sistema_id` | uuid | sí | Sistema o cápsula al que pertenece. |
| `nombre` | text | sí | Nombre del elemento. |
| `orden` | integer | sí | Orden en la pantalla. |
| `activo` | boolean | sí | No = ya no aparece para nuevos trabajos. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `costo_pieza_nueva` | numeric(12,2) | no | Costo de fabricar o comprar la pieza nueva. Si reparar la unidad cuesta más que umbral_renovado_pct de esto, conviene pieza nueva. |

## facturas_adjuntos

PDF y XML de la factura que sube el proveedor en su portal. contenido = base64 (PDF) o el texto del XML. Se leen con ver_factura_adjunto().

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `invitacion_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `nombre` | text | sí |  |
| `bytes` | integer | no |  |
| `contenido` | text | sí |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## feriados

Feriados: el taller trabaja y se devuelve con un día libre entre semana (suma al saldo de días libres de quien trabajó).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `nombre` | text | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## fichas_mantenimiento

Ficha técnica por marca y modelo: la heredan todos los vehículos con esa marca y modelo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `marca` | text | sí |  |
| `modelo` | text | sí |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## fichas_mantenimiento_items

Líquidos y filtros de una ficha (ficha_id) o la excepción de un vehículo (vehiculo_id). En la excepción, cantidad 0 = ese carro no lleva.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `ficha_id` | uuid | no |  |
| `vehiculo_id` | uuid | no |  |
| `componente_id` | uuid | sí |  |
| `cantidad` | numeric(10,2) | no |  |
| `especificacion` | text | no |  |
| `articulo_id` | uuid | no |  |
| `cantidad_articulo` | numeric(10,3) | no | Cuánto se saca del kardex en la unidad del artículo (ej. 18 L = 4,75 galones). Vacío = igual a cantidad. |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## flota_claves_pc

Claves de la PC que sincroniza la flota (cifradas con bcrypt). Solo una activa; las anteriores quedan desactivadas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `clave_cifrada` | text | sí |  |
| `activa` | boolean | sí |  |
| `creada_en` | timestamptz | sí |  |
| `creada_por` | uuid | no |  |
| `ultima_vez` | timestamptz | no |  |
| `usos` | integer | sí |  |
| `ultima_consulta` | timestamptz | no | Última vez que la PC preguntó si hay pedido (sirve para saber si la PC está prendida). |

## flota_nube

Sincronización de la flota desde Cloudflare (074): última consulta, último resultado correcto y último error.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | integer | sí |  |
| `ultimo_intento` | timestamptz | no |  |
| `ultimo_ok` | timestamptz | no |  |
| `ultimo_error` | text | no |  |
| `ultimo_error_en` | timestamptz | no |  |

## flota_pedidos_sincronizar

Pedidos de "Sincronizar ahora" (botón en Flota). La PC de la oficina los atiende en menos de 1 minuto.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `pedido_en` | timestamptz | sí |  |
| `pedido_por` | uuid | no |  |
| `atendido_en` | timestamptz | no |  |

## flota_sincronizaciones

Bitácora de cada sincronización con el sistema de flota: cuántas unidades llegaron, nuevas, cambios de km y de chofer.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `origen` | text | sí |  |
| `total` | integer | sí |  |
| `nuevas` | integer | sí |  |
| `actualizadas` | integer | sí |  |
| `km_actualizados` | integer | sí |  |
| `choferes_nuevos` | integer | sí |  |
| `cambios_chofer` | integer | sí |  |
| `no_vinieron` | integer | sí |  |
| `detalle` | jsonb | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## friccion_insumos

Insumos (bandas, remaches, pegamento…) que bodega principal despacha a una orden de fricción. Salen del kardex.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_id` | uuid | sí |  |
| `articulo_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `costo_unitario` | numeric | sí |  |
| `movimiento_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## friccion_ordenes

Cada pieza (o lote de piezas iguales) que entra al taller de fricción para reconstruir.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `fecha_recibido` | date | sí |  |
| `trabajo_id` | uuid | sí |  |
| `cantidad` | integer | sí |  |
| `descripcion` | text | no |  |
| `origen` | text | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `vehiculo_id` | uuid | no |  |
| `tecnico_id` | uuid | no |  |
| `estado` | text | sí |  |
| `iniciado_en` | timestamptz | no |  |
| `terminado_en` | timestamptz | no |  |
| `horas_reales` | numeric(6,2) | no |  |
| `entregado_en` | timestamptz | no |  |
| `destino` | text | no |  |
| `articulo_destino_id` | uuid | no |  |
| `movimiento_entrada_id` | uuid | no |  |
| `motivo_no_reparable` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## friccion_trabajos

Trabajos que hace el taller de fricción (pieza + trabajo).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `pieza` | text | sí |  |
| `nombre` | text | sí |  |
| `horas_estandar` | numeric(6,2) | no |  |
| `precio_nuevo` | numeric(12,2) | no | Precio de referencia de la pieza NUEVA: sirve para calcular cuánto se ahorra reconstruyendo. |
| `articulo_reconstruido_id` | uuid | no | Artículo del kardex donde entra la pieza reconstruida cuando se entrega a bodega. |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## herramientas_prestamos

Préstamos de herramientas a técnicos (PENDIENTE / RECIBIDO).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `fecha` | date | sí |  |
| `herramienta` | text | sí |  |
| `tecnico` | text | sí |  |
| `estado` | text | sí |  |
| `comentario` | text | no |  |
| `kardex_registro` | text | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## historial_estados_ot

Cada cambio de estado de la OT. Sirve para medir el tiempo en cada estado.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `estado_anterior` | text | no | Estado de donde sale. |
| `estado_nuevo` | text | sí | Estado al que entra. |
| `fecha_hora` | timestamptz | sí | Cuándo. |
| `usuario_id` | uuid | no | Quién. |
| `comentario` | text | no | Opcional. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## historial_estados_vehiculo

Tramos de cada estado del vehículo (activo, parado, venta, trámite) con sus fechas. Lo llena el sistema.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `vehiculo_id` | uuid | sí | Vehículo. |
| `estado` | text | sí | Estado en ese tramo. |
| `desde` | date | sí | Inicio del tramo. |
| `hasta` | date | no | Fin del tramo (vacío = estado actual). |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## horas_extras

Horas extras del personal del taller. Las registra Gestión de personal y las valida el maestro; solo las validadas entran a la nómina.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `tecnico_id` | uuid | sí |  |
| `horas` | numeric(5,2) | sí |  |
| `recargo` | integer | sí | 50 o 100 (%). Por defecto el parámetro recargo_horas_extras; solo el maestro lo cambia. |
| `motivo` | text | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `estado` | text | sí | registrada → validada / rechazada (maestro). |
| `validado_por` | uuid | no |  |
| `validado_en` | timestamptz | no |  |
| `comentario` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## importaciones_kardex

Cada importación de inventario_datos.json, con su reporte de verificación de saldos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `archivo` | text | no |  |
| `guardado_kardex` | timestamptz | no |  |
| `guardado_por` | text | no |  |
| `estado` | text | sí |  |
| `resumen` | jsonb | sí |  |
| `verificacion` | jsonb | no |  |
| `terminado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## intervenciones

Intervenciones de cada componente (cápsula), con su tiempo estándar en horas-hombre totales. Sirven para todos los elementos del componente.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `sistema_id` | uuid | sí | Componente (cápsula) al que pertenece. |
| `nombre` | text | sí | Nombre de la intervención (ej. Resoldar, Enderezar, Reponer). |
| `horas_estandar` | numeric(7,3) | sí | Horas-hombre totales del trabajo (3 decimales: 5 min = 0,083 h). Si exige dos personas, ya viene multiplicado. |
| `sistema_preventivo_id` | uuid | no | Sistema preventivo que alimenta en el registro de componentes (opcional). |
| `orden` | integer | sí | Orden en la pantalla. |
| `activo` | boolean | sí | No = ya no aparece para nuevos trabajos. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `codigo` | text | no | Código del trabajo en el tempario (opcional). |
| `grupo` | text | no | Sub-categoría dentro de la cápsula (ej. Checklist, Eléctricos puntuales, Electrónicos). Ordena y agrupa la lista. |
| `nota` | text | no | Nota visible al elegir el trabajo (ej. duración total estimada con esperas). |
| `horas_4x4` | numeric(7,3) | no | Montacargas: horas del tempario para equipos 4x4 (Hangcha). Vacío = las mismas horas normales (094). |

## inv_cierres

Cierre de mes del kardex. CERRADO bloquea movimientos y conteos con fecha de ese mes.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `mes` | text | sí |  |
| `estado` | text | sí |  |
| `fecha` | date | sí |  |
| `por` | text | no |  |
| `resumen` | jsonb | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## inv_conteos_mes

Comparación mensual: saldo del sistema contable y conteo físico por artículo y mes.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `mes` | text | sí |  |
| `articulo_id` | uuid | sí |  |
| `saldo_sistema` | numeric(14,3) | no |  |
| `fisico` | numeric(14,3) | no |  |
| `criterio` | text | no |  |
| `observacion` | text | no |  |
| `importacion_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## inv_toma_lineas

Artículos de una hoja de conteo: físico contado, saldo del kardex al contar y resultado del ajuste.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `toma_id` | uuid | sí |  |
| `articulo_id` | uuid | sí |  |
| `fisico` | numeric(14,3) | no |  |
| `calculado` | numeric(14,3) | no |  |
| `fecha_conteo` | date | no |  |
| `contado_por` | text | no |  |
| `observacion` | text | no |  |
| `ajuste` | text | no |  |
| `movimiento_id` | uuid | no |  |
| `importacion_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## inv_tomas

Hojas de conteo (conteo cíclico): EN CONTEO → POR APROBAR → APROBADO (genera ajustes CONTEO) o ANULADO.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `fecha` | date | sí |  |
| `nombre` | text | sí |  |
| `responsable` | text | no |  |
| `estado` | text | sí |  |
| `ciego` | boolean | sí | Sí = quien cuenta no ve el saldo del kardex. |
| `creado_por_texto` | text | no |  |
| `enviado_por` | text | no |  |
| `enviado_fecha` | date | no |  |
| `aprobado_por` | text | no |  |
| `aprobado_fecha` | date | no |  |
| `n_ajustes` | integer | no |  |
| `importacion_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `corte` | date | no | Fecha de corte (051): el saldo del kardex se compara a esa fecha y el ajuste queda con esa fecha. |

## items_checklist

Elementos y documentos del checklist de ingreso y salida.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Extintor vigente, Triángulos, Matrícula, SOAT… |
| `grupo` | text | sí | Seguridad / Documentos / Exterior / Carga. |
| `tipo_vehiculo_id` | uuid | no | Vacío = aplica a todos. |
| `orden` | integer | sí | Orden en pantalla. |
| `activo` | boolean | sí | Visible. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `valor_reposicion` | numeric(10,2) | no | Valor a descontar al chofer si el accesorio falta al recibir la unidad (vacío = sin valor definido). |

## kardex_importado

Colecciones del kardex anterior guardadas completas (compras, herramientas, conteos, cambios, Hunter…) hasta que su pantalla esté construida.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `coleccion` | text | sí |  |
| `id_kardex` | text | sí |  |
| `datos` | jsonb | sí |  |
| `eliminado` | boolean | sí |  |
| `importacion_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## lineas_trabajo

Cada trabajo dentro de una OT.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `numero_linea` | integer | sí | 1, 2, 3… |
| `sistema_id` | uuid | sí | Sistema intervenido. |
| `tipo_mantenimiento` | text | sí | preventivo / correctivo. |
| `area_taller_id` | uuid | sí | Mecánico, Soldadura, Lavadora o Externos. |
| `ejecutor` | text | sí | interno / tercero. |
| `descripcion` | text | sí | Qué se hace. |
| `tecnico_id` | uuid | no | Responsable. |
| `horas_estimadas` | numeric(10,1) | no | Estimado. |
| `estado` | text | sí | pendiente / en_proceso / esperando_repuestos / en_tercero / terminada. |
| `categoria_gasto_id` | uuid | no | Automática según sistema y tipo. |
| `categoria_manual` | boolean | sí | Sí = alguien la cambió a mano. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## lineas_venta

Líneas de venta (repuestos, llantas, lubricantes, mano de obra…) con su margen objetivo y su margen mínimo sobre el precio de venta.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `codigo` | text | sí |  |
| `nombre` | text | sí |  |
| `tipo` | text | sí |  |
| `margen_objetivo` | numeric(5,2) | sí | Margen sobre el PRECIO de venta: precio = costo ÷ (1 − margen). Con 30 %, un costo de $100 se vende a $142,86 (no a $130). |
| `margen_minimo` | numeric(5,2) | sí | Por debajo de este margen el descuento no se permite (dejaría de ser rentable). |
| `palabras` | text | no | Palabras del nombre del artículo para asignarlo solo a esta línea (separadas por coma). |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## listas_valores

Listas editables: causas de daño, motivos de imprevisto, de no realizado y de descarte, tipos de novedad de personal y checklists de control de calidad.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `lista` | text | sí | causa_dano / motivo_imprevisto / motivo_no_realizado / motivo_descarte / tipo_novedad_personal / checklist_calidad / listas del kardex: motivo_llanta / kit_embrague / frenos / aceite / inyeccion / criterio / estado_compra / estado_herramienta. |
| `valor` | text | sí | Texto que se elige en la pantalla. |
| `descripcion` | text | no | Ayuda opcional. |
| `taller` | text | no | Solo para un taller (mecanica / soldadura); vacío = ambos. |
| `orden` | integer | sí | Orden en la lista. |
| `activo` | boolean | sí | No = ya no se ofrece. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## llamados_taller

Unidades llamadas a taller que todavía no llegan (1er llamado, 2do llamado…). Cuando llega y se abre la OT, el llamado se cierra solo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `descripcion` | text | no |  |
| `llamados` | integer | sí |  |
| `ultimo_llamado` | timestamptz | sí |  |
| `estado` | text | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `observacion` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## llantas_registro

Estado de cada llanta por posición: en el acta de entrega, en la de recepción, al ingresar a la OT y las novedades de la OT con su acción.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `momento` | text | sí |  |
| `acta_entrega_id` | uuid | no |  |
| `acta_recepcion_id` | uuid | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `posicion` | text | sí | E<eje>-<lado>: I/D (eje simple), IE/II/DI/DE (eje doble: izquierda exterior/interior, derecha interior/exterior). R1, R2 = llanta de emergencia. |
| `estado` | text | sí | ok / desgaste / corte (corte o chichón) / perforada / reventada / presion_baja / falta. |
| `labrado_mm` | numeric(4,1) | no |  |
| `marca` | text | no |  |
| `serie` | text | no | Número de serie (número de fuego) de la llanta, si se controla. |
| `accion` | text | sí | Solo en novedades de la OT: ninguna / cambio / reparacion / rotacion / calibracion. |
| `ot_repuesto_id` | uuid | no | Si la acción es cambio: el despacho de bodega de la llanta nueva. |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## mc_asignaciones

Qué operador tiene asignado cada montacargas y desde cuándo. La asignación vigente es la que no tiene "hasta".

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `operador_id` | uuid | sí |  |
| `desde` | timestamptz | sí |  |
| `hasta` | timestamptz | no |  |
| `motivo` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## mc_checklist_items

Puntos del checklist 360 de montacargas. Crítico = si falla, el equipo queda NO APTO.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden` | integer | sí |  |
| `grupo` | text | sí |  |
| `descripcion` | text | sí |  |
| `critico` | boolean | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## mc_inspeccion_items

Respuesta a cada punto del checklist 360. Observación o falla = novedad; se cierra cuando el supervisor la atiende (con comentario y OT si la hubo).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `inspeccion_id` | uuid | sí |  |
| `item_id` | uuid | no |  |
| `grupo` | text | no |  |
| `descripcion` | text | sí |  |
| `critico` | boolean | sí |  |
| `estado` | text | sí |  |
| `comentario` | text | no |  |
| `atendida` | boolean | sí |  |
| `atendida_en` | timestamptz | no |  |
| `atendida_por` | uuid | no |  |
| `atencion` | text | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## mc_inspecciones

Revisiones 360 de montacargas: quién la hizo, a quién estaba asignado el equipo, horómetro, calificación sobre 100 y resultado.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `operador_id` | uuid | sí |  |
| `asignado_id` | uuid | no |  |
| `fecha` | timestamptz | sí |  |
| `turno` | text | no |  |
| `horometro` | numeric(10,1) | no |  |
| `calificacion` | numeric(5,1) | sí |  |
| `resultado` | text | sí |  |
| `fallas` | integer | sí |  |
| `observaciones` | integer | sí |  |
| `comentario` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `revisada_en` | timestamptz | no | Cuándo la revisó el administrativo de Solumar (o la supervisión de montacargas). |
| `revisada_por` | uuid | no |  |
| `revision_comentario` | text | no | Comentario de quien revisó la revisión 360. |

## movimientos_inventario

Entradas y salidas de bodega. Saldo = saldo inicial + entradas − salidas. Nada se borra: se anula con motivo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `fecha` | date | sí |  |
| `articulo_id` | uuid | sí |  |
| `entrada` | numeric(14,3) | sí |  |
| `salida` | numeric(14,3) | sí |  |
| `ot_referencia` | text | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `movil` | text | no |  |
| `vehiculo_id` | uuid | no |  |
| `proveedor` | text | no |  |
| `factura` | text | no |  |
| `e2` | text | no |  |
| `s3` | text | no |  |
| `km` | numeric(14,3) | no |  |
| `llanta` | text | no |  |
| `motivo_llanta` | text | no |  |
| `kit_embrague` | text | no |  |
| `frenos` | text | no |  |
| `aceite` | text | no |  |
| `inyeccion` | text | no |  |
| `observacion` | text | no |  |
| `ajuste` | text | no | CONTEO o CIERRE: ajuste de saldo aprobado con clave. |
| `ajuste_toma` | text | no |  |
| `ajuste_mes` | text | no |  |
| `origen` | text | sí | kardex = importado del archivo anterior; manual = ingresado en Inventarios; ot = generado desde la OT (bodega). |
| `kardex_registro` | text | no |  |
| `kardex_modificado` | timestamptz | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## nomina_lineas

Una línea por técnico: indicador de tiempo estándar, piso, base, variable, horas extras validadas, incentivo, ajuste y total.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nomina_id` | uuid | sí |  |
| `tecnico_id` | uuid | sí |  |
| `codigo` | text | no |  |
| `nombres` | text | no |  |
| `cargo` | text | no |  |
| `especialidad` | text | no |  |
| `fecha_ingreso` | date | no |  |
| `acta_herramientas` | date | no |  |
| `horas_presentes` | numeric(8,2) | sí |  |
| `horas_estandar` | numeric(8,2) | sí |  |
| `horas_imprevistos` | numeric(8,2) | sí |  |
| `indicador` | numeric(6,1) | no | (horas estándar + imprevistos aprobados) ÷ horas presentes × 100. Es la misma utilización de los tableros. |
| `piso_calculado` | text | sí |  |
| `piso_manual` | text | no | Piso marcado a mano por el maestro (con motivo); si está vacío vale el calculado. |
| `piso_motivo` | text | no |  |
| `sueldo_base` | numeric(10,2) | sí |  |
| `variable` | numeric(10,2) | sí |  |
| `horas_extras_50` | numeric(8,2) | sí |  |
| `horas_extras_100` | numeric(8,2) | sí |  |
| `valor_hora` | numeric(10,4) | sí | Sueldo base ÷ 30 ÷ 8 (como la hoja HE). |
| `valor_horas_extras` | numeric(10,2) | sí |  |
| `incentivo_noche` | numeric(10,2) | sí |  |
| `ajuste` | numeric(10,2) | sí |  |
| `ajuste_motivo` | text | no |  |
| `total` | numeric(10,2) | sí |  |
| `observacion` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `grupo` | text | sí | 136: operativa (técnicos, con pisos) o administrativa (controlistas, bodega, oficina; sin pisos). |
| `fuera` | boolean | sí | 136: la ficha se desactivó; la línea no suma ni sale en el reporte. |
| `dias_presente` | integer | sí | 136: días presente, con atraso o con permiso en el período. |
| `atrasos` | integer | sí | 136: días con atraso. |
| `faltas` | integer | sí | 136: faltas. |
| `dias_libres` | integer | sí | 136: días libres. |
| `dias_vacaciones` | integer | sí | 136: días de vacaciones. |
| `dias_licencia` | integer | sí | 136: días de licencia médica. |

## nominas

Nómina del taller por período (24 a 23 por defecto). Borrador se recalcula; cerrada queda fija para RRHH.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `desde` | date | sí |  |
| `hasta` | date | sí |  |
| `titulo` | text | sí |  |
| `estado` | text | sí |  |
| `piso0_pct` | numeric(6,2) | sí |  |
| `piso1_pct` | numeric(6,2) | sí |  |
| `piso2_pct` | numeric(6,2) | sí |  |
| `cerrada_por` | uuid | no |  |
| `cerrada_en` | timestamptz | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## notif_suscripciones

Equipos (celular o computadora) donde cada usuario activó los avisos. Si el equipo ya no responde, queda activo = false.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `usuario_id` | uuid | sí |  |
| `endpoint` | text | sí |  |
| `p256dh` | text | sí |  |
| `auth` | text | sí |  |
| `equipo` | text | no |  |
| `activo` | boolean | sí |  |
| `ultimo_error` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `actualizado_en` | timestamptz | no |  |

## notificaciones

Avisos de cada usuario (campanita). Los crea el sistema con _notificar. No se borran: se marcan leídos (leida_en). clave evita repetir el mismo aviso mientras no se lea.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `usuario_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `titulo` | text | sí |  |
| `texto` | text | no |  |
| `enlace` | text | no |  |
| `clave` | text | no |  |
| `veces` | integer | sí |  |
| `creado_en` | timestamptz | sí |  |
| `actualizado_en` | timestamptz | no |  |
| `leida_en` | timestamptz | no |  |

## novedades_personal

Novedades de la jornada (tipo de Maestros → Listas: permiso, capacitación, calamidad, llamado de atención, reconocimiento…).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `tecnico_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `horas` | numeric(5,2) | no |  |
| `comentario` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## odometro_diario

Última lectura de km (u horas) de cada unidad en cada día (hora de Ecuador). Se llena sola cuando sube vehiculos.lectura_actual.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `fecha` | date | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `km` | numeric(12,1) | sí | Lectura más alta del día (odómetro u horómetro). |
| `actualizado_en` | timestamptz | sí |  |

## ordenes_trabajo

Orden de trabajo del taller. Se abre directamente al ingresar el vehículo; no depende de las actas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `numero` | text | sí | OT-2026-00001. |
| `id_local` | uuid | no | Identificador generado en la tablet; evita duplicados al sincronizar sin conexión. |
| `vehiculo_id` | uuid | no | Vehículo. Puede ir vacío solo en fabricación para stock. |
| `conductor_id` | uuid | no | Conductor que trae el vehículo al taller (opcional). |
| `lectura` | numeric(10,1) | no | Km u horómetro al ingresar (vacío en fabricación para stock). |
| `motivo_ingreso` | text | sí | Tipo de OT: preventivo / correctivo / siniestro (golpe/siniestro) / llantas / fabricacion / renovado / inspeccion / rescate / reparacion_stock (100: reparación de repuestos para stock, sin unidad). |
| `falla_reportada` | text | no | Falla que reporta el conductor al ingresar. |
| `prioridad` | text | sí | alta / media / baja. |
| `inmovilizado` | boolean | sí | El vehículo no puede operar. |
| `estado` | text | sí | recepcion / diagnostico / cotizando / esperando_repuestos / en_reparacion / control_calidad / listo_entrega / entregado. |
| `diagnostico` | text | no | Diagnóstico del jefe de taller. |
| `jefe_taller_id` | uuid | no | Responsable. |
| `fecha_apertura` | timestamptz | sí | Ingreso del vehículo al taller (inicio del tiempo parado). |
| `fecha_cierre` | timestamptz | no | Fecha y hora de cierre (vehículo entregado por el taller). |
| `horas_parado` | numeric(10,1) | no | Apertura → cierre, en horas. Se calcula al cerrar. |
| `total_horas_internas` | numeric(10,1) | no | Suma de horas de técnicos. Se calcula al cerrar. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `formato` | text | sí | anterior (OT de la versión anterior, con lineas_trabajo) / segmentos (OT por segmentos de la especificación unificada). |
| `combustible` | text | no | Combustible al ingresar: E / 1/4 / 1/2 / 3/4 / F. |
| `fabricacion_descripcion` | text | no | Fabricación para stock: qué se fabrica (ej. portallantas). |
| `fabricacion_cantidad` | integer | no | Fabricación para stock: cuántas unidades. |
| `centro_costo_id` | uuid | no | Centro de costo del vehículo al abrir la OT (las rentadas van a MNTOPL3RAS). |
| `cliente_id` | uuid | no | Cliente, si la unidad es rentada (para el reporte por cliente). |
| `observaciones_recepcion` | text | no | Observaciones generales de la recepción (segmento 1). |
| `obs_supervisor_mecanica` | text | no | Observación del supervisor en el segmento 4 (trabajos de mecánica). |
| `obs_supervisor_soldadura` | text | no | Observación del supervisor en el segmento 5 (trabajos de soldadura). |
| `fecha_compromiso` | date | no | Fecha prometida de entrega. Si está vacía se usa apertura + dias_objetivo_ot. Sirve para OT atrasadas y cumplimiento de fecha. |
| `locacion` | text | no | Dónde se atiende la unidad (lista locacion_taller): Distrilógico, soldadura, lavadora, taller externo… |
| `programa` | text | no | programado / fuera_programa / unidad_parada. Vacío = se deduce (preventivo = programado; unidad en parados = unidad parada). |
| `prioridad_flota` | text | no | Prioridad de flota propia (lista prioridad_flota). |
| `observacion_tablero` | text | no |  |
| `revision_por` | uuid | no | Quién hizo (o completó) la revisión de la unidad: checklist y daños. |
| `revision_en` | timestamptz | no |  |
| `sin_cotizacion_motivo` | text | no | Carro rentado que se cierra sin cotización de Ventas: motivo (garantía, cortesía…). Lo pone el maestro o el gerente (093). |
| `sin_cotizacion_por` | uuid | no |  |
| `sin_cotizacion_en` | timestamptz | no |  |
| `reaperturas` | integer | sí | Cuántas veces el maestro reabrió esta OT después de cerrada (097). |
| `reabierta_en` | timestamptz | no | Fecha y hora de la última reapertura (097). |
| `reabierta_por` | uuid | no | Maestro que la reabrió por última vez (097). |
| `reabierta_motivo` | text | no | Observación de la última reapertura (097). |

## ot_actas_entrega

Acta de entrega del vehículo: km de salida, combustible, quién recibe, checklist y firmas (imágenes guardadas en la base).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `fecha_hora` | timestamptz | sí |  |
| `km_salida` | numeric(10,1) | no |  |
| `combustible` | text | no |  |
| `conductor_id` | uuid | no |  |
| `recibe_nombre` | text | no |  |
| `checklist` | jsonb | sí |  |
| `observaciones` | text | no |  |
| `firma_recibe` | text | no |  |
| `firma_entrega` | text | no |  |
| `entregado_por` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ot_checklist

Checklist de recepción de la OT (segmento 1).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `item_checklist_id` | uuid | sí | Ítem del checklist de recepción (Maestros). |
| `resultado` | text | sí | ok / falta / danado. |
| `observacion` | text | no | Detalle si falta o está dañado. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_control_calidad

Control de calidad por taller (checklist de Maestros → Listas). Lo hace un usuario distinto de los técnicos de la OT.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `taller` | text | sí |  |
| `resultado` | text | sí |  |
| `items` | jsonb | sí |  |
| `observacion` | text | no |  |
| `trabajo_reabierto` | uuid | no |  |
| `motivo_rechazo` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ot_cotizaciones

Cotizaciones de cada trabajo de tercero (cuadro comparativo).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tercero_id` | uuid | sí |  |
| `proveedor_id` | uuid | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `iva_pct` | numeric(5,2) | sí |  |
| `total` | numeric(12,2) | no |  |
| `plazo_dias` | integer | no |  |
| `garantia` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `origen` | text | sí |  |

## ot_hallazgos

Segmento 3: trabajos que se encontraron en la revisión y que el chofer no reportó. Los registra el supervisor.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `numero_linea` | integer | sí | Número de línea dentro de la OT. |
| `descripcion` | text | sí | Qué se encontró. |
| `taller` | text | sí | mecanica / soldadura. |
| `sistema_id` | uuid | no | Cápsula relacionada (opcional). |
| `estado` | text | sí | pendiente = por atender / aprobado = atendido (tiene trabajo con origen hallazgo) / descartado. Ya no hay aprobación previa. |
| `motivo` | text | no | Motivo obligatorio si se descarta. |
| `comentario` | text | no | Comentario libre. |
| `resuelto_por` | uuid | no | Quién lo aprobó o descartó. |
| `resuelto_en` | timestamptz | no | Cuándo. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_imprevistos

Imprevistos durante el trabajo. Los aprobados no le restan producción al técnico.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `trabajo_id` | uuid | sí | Trabajo afectado. |
| `tecnico_id` | uuid | sí | Técnico afectado. |
| `motivo` | text | sí | Motivo (lista de Maestros). |
| `detalle` | text | no | Texto libre. |
| `minutos` | integer | sí | Minutos de afectación. |
| `estado` | text | sí | pendiente / aprobado / rechazado (lo decide el supervisor). |
| `resuelto_por` | uuid | no | Quién lo aprobó o rechazó. |
| `resuelto_en` | timestamptz | no | Cuándo. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_inspecciones

“Inspeccionado OK” de cada cápsula en la OT: se revisó sin novedades.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `sistema_id` | uuid | sí | Cápsula inspeccionada. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_lineas_ventas

Líneas libres que el usuario de ventas agrega a la OT (descripción, cantidad y precio sin IVA), para cobrar al cliente lo que no está en el tempario.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `descripcion` | text | sí |  |
| `cantidad` | numeric(10,2) | sí |  |
| `precio_unitario` | numeric(12,2) | sí |  |
| `total` | numeric(12,2) | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `linea_venta_id` | uuid | no | Línea de venta (Llantas, Filtros…): define el margen. Se busca sola por las palabras de la descripción. |
| `costo_unitario` | numeric(12,4) | no | Costo de compra de lo que se cobra (no está en kardex). Solo lo ven ventas y quien ve costos. |
| `margen_pct` | numeric(5,2) | no | Margen real sobre el precio de venta con que quedó la línea. |

## ot_recetas_cargadas

Qué receta preventiva (plan e intervalo) se cargó en cada OT.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `plan_id` | uuid | sí |  |
| `km_intervalo` | numeric(12,1) | sí |  |
| `trabajos` | integer | sí |  |
| `hallazgos` | integer | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |

## ot_repuestos

Segmento 6 de la OT: repuestos e insumos despachados por bodega. Cada línea genera su salida en el kardex (movimiento_id).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `numero_linea` | integer | sí |  |
| `articulo_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `tecnico_id` | uuid | no | Técnico que retiró el repuesto en ventanilla. |
| `trabajo_id` | uuid | no | Trabajo de la OT (segmento 4 o 5) al que va el repuesto. Vacío si no corresponde a un trabajo concreto. |
| `taller` | text | sí | mecanica / soldadura. Sale del trabajo, o lo elige el bodeguero. |
| `costo_unitario` | numeric | sí | Costo promedio usado al despachar (solo contables; extracontables = 0, sin costo). |
| `llanta` | text | no |  |
| `motivo_llanta` | text | no |  |
| `kit_embrague` | text | no |  |
| `frenos` | text | no |  |
| `aceite` | text | no |  |
| `inyeccion` | text | no |  |
| `observacion` | text | no |  |
| `movimiento_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `foto_retirado` | text | no | Ruta de la foto del repuesto retirado (se exige cuando exigir_foto_repuesto_retirado = si). |
| `llanta_marca` | text | no | 100: marca de la llanta despachada (en mayúsculas). |
| `llanta_serie` | text | no | 100: serie o DOT de la llanta despachada. |

## ot_repuestos_cambios

Cambios que bodega pide sobre un repuesto ya despachado a una OT (corregir o anular). Los aprueba el maestro o quien tenga aprobar_cambios_bodega.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `repuesto_id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `tipo` | text | sí |  |
| `datos` | jsonb | no |  |
| `motivo` | text | sí |  |
| `estado` | text | sí |  |
| `comentario` | text | no |  |
| `resuelto_por` | uuid | no |  |
| `resuelto_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ot_repuestos_devoluciones

Devoluciones a bodega de una línea de repuesto: cada una genera una entrada en el kardex enlazada a la OT.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `repuesto_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `motivo` | text | sí |  |
| `movimiento_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ot_solicitudes

Segmento 2: lo que reporta el chofer. Cada línea termina atendida, no realizada o descartada.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `numero_linea` | integer | sí | Número de línea dentro de la OT. |
| `descripcion` | text | sí | Lo que reporta el chofer. |
| `taller_sugerido` | text | sí | mecanica / soldadura. |
| `estado` | text | sí | pendiente / atendida (se convirtió en trabajos) / no_realizada / descartada. |
| `motivo` | text | no | Motivo obligatorio si no se realizó o se descartó (de las listas de Maestros). |
| `comentario` | text | no | Comentario libre. |
| `resuelto_por` | uuid | no | Quién la cerró. |
| `resuelto_en` | timestamptz | no | Cuándo se cerró. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_terceros

Segmento 7: trabajos enviados a talleres externos. Estados: cotizando → aprobado → en_taller → retornado → facturado.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | sí |  |
| `numero_linea` | integer | sí |  |
| `descripcion` | text | sí |  |
| `taller` | text | sí |  |
| `trabajo_id` | uuid | no |  |
| `proveedor_id` | uuid | no |  |
| `estado` | text | sí |  |
| `cotizacion_id` | uuid | no |  |
| `monto_aprobado` | numeric(12,2) | no |  |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `aprobado_nivel` | text | no | supervisor / maestro. Pasado el límite semanal o el monto, solo aprueba el maestro. |
| `oc_numero` | text | no |  |
| `fecha_salida` | date | no |  |
| `fecha_retorno` | date | no |  |
| `factura_numero` | text | no |  |
| `factura_valor` | numeric(12,2) | no |  |
| `garantia_dias` | integer | no |  |
| `garantia_km` | integer | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `factura_xml` | text | no |  |
| `factura_fecha` | date | no |  |

## ot_trabajo_tecnicos

Técnicos de cada trabajo y reparto de las horas-hombre (por defecto en partes iguales).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `trabajo_id` | uuid | sí | Trabajo. |
| `tecnico_id` | uuid | sí | Técnico. |
| `porcentaje` | numeric(5,2) | sí | Parte de las horas que le corresponde (los del trabajo suman 100). |
| `horas` | numeric(8,2) | sí | Horas estándar que se le acreditan = horas del trabajo × porcentaje. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## ot_trabajos

Segmentos 4 (mecánica) y 5 (soldadura): cada trabajo registrado desde las cápsulas del ambiente.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `orden_trabajo_id` | uuid | sí | OT. |
| `numero_linea` | integer | sí | Número de línea dentro de la OT. |
| `taller` | text | sí | mecanica (segmento 4) / soldadura (segmento 5). Sale de la cápsula. |
| `sistema_id` | uuid | sí | Cápsula (sistema o componente). |
| `elemento_id` | uuid | no | Elemento atendido. |
| `intervencion_id` | uuid | sí | Intervención del catálogo. |
| `sistema_nombre` | text | sí | Nombre de la cápsula al momento de registrar (no cambia si el catálogo cambia). |
| `elemento_nombre` | text | no | Nombre del elemento al momento de registrar. |
| `intervencion_nombre` | text | sí | Nombre de la intervención al momento de registrar. |
| `horas_unitarias` | numeric(7,3) | sí | Horas estándar del catálogo al momento de registrar (3 decimales). |
| `cantidad` | numeric(8,2) | sí | En modo bloques: cuántos bloques de tiempo tomó el trabajo (0 = todavía sin registrar). En modo tempario: unidades. |
| `complejidad_id` | uuid | no | Complejidad (si la cápsula aplica complejidad). |
| `complejidad_nombre` | text | no | Nombre de la complejidad al registrar. |
| `multiplicador` | numeric(4,2) | sí | Multiplicador de complejidad usado (1 si no aplica). |
| `horas_estandar` | numeric(8,2) | sí | Horas-hombre totales = horas unitarias × cantidad × multiplicador. |
| `estado` | text | sí | pendiente / en_proceso / terminado / no_realizado. Lo cambia el supervisor. |
| `origen` | text | sí | chofer (solicitud) / hallazgo / preventivo. |
| `solicitud_id` | uuid | no | Línea de la solicitud del chofer que atiende. |
| `hallazgo_id` | uuid | no | Hallazgo del que sale. |
| `causa` | text | no | Causa del daño (lista de Maestros). |
| `material_base` | text | no | Soldadura: inoxidable / hierro_negro. |
| `observacion` | text | no | Observación del registro del trabajo. |
| `motivo_no_realizado` | text | no | Motivo obligatorio si el trabajo no se realizó (queda pendiente de la unidad). |
| `detalle_no_realizado` | text | no | Detalle libre del no realizado. |
| `terminado_en` | timestamptz | no | Cuándo se marcó terminado. |
| `terminado_por` | uuid | no | Quién lo marcó terminado (supervisor). |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `modo_horas` | text | sí | bloques = horas_unitarias es el bloque (0:30) y cantidad = número de bloques; tempario = cálculo anterior (tempario × cantidad × complejidad). |
| `horas_tempario` | numeric(6,2) | no | Horas del tempario del trabajo (referencia; en modo bloques no se usa para producción). |
| `horas_registradas` | numeric(8,2) | no | Bloques × 0:30 que se registraron (en modo bloques). |
| `excede_sin_novedad` | boolean | sí | Se registró más tiempo que el tempario sin un imprevisto aprobado: se reconoce solo el tempario (horas_estandar). |
| `fecha_programada` | date | no | 100: día en que se hace o se programa el trabajo (unidades paradas que avanzan día a día). |

## parados

Tabla de parados: una fila por cada vez que una unidad queda parada, hasta que se libera. Días, atraso y lucro cesante se calculan solos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `vehiculo_id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `area` | text | no |  |
| `tipo_id` | uuid | sí |  |
| `categoria` | text | no |  |
| `turno` | text | sí |  |
| `fecha_parada` | date | sí |  |
| `pronostico_inicial` | date | no |  |
| `pronostico_actual` | date | no | Pronóstico de salida vigente; cada cambio queda en el seguimiento. |
| `dias_estandar` | integer | sí |  |
| `responsable` | text | no |  |
| `observacion` | text | no |  |
| `repuestos_faltantes` | text | no |  |
| `estimacion` | numeric(12,2) | no |  |
| `taller_externo` | text | no |  |
| `lucro_dia` | numeric(10,2) | no | Lucro cesante por día de esta unidad (vacío = parámetro lucro_cesante_dia). |
| `proyecto_lucro` | boolean | sí | Unidad en proyecto de lucro cesante (sección aparte en la tabla). |
| `revision_jd_1` | date | no |  |
| `revision_jd_2` | date | no |  |
| `observacion_jd` | text | no |  |
| `estado` | text | sí |  |
| `fecha_salida` | date | no |  |
| `comentario_salida` | text | no |  |
| `origen` | text | sí | Quién la puso en parados: manual / cuadrilla (revisión no apta) / ot / sin_chofer (revisada y sin chofer pasados los días del parámetro cuadrilla_dias_sin_chofer). |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## parados_seguimiento

Bitácora del parado: novedades, cambios de pronóstico y revisiones del jefe.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `parado_id` | uuid | sí |  |
| `fecha_hora` | timestamptz | sí |  |
| `texto` | text | sí |  |
| `automatico` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## parados_tipos

Tipo de daño de una unidad parada y sus días estándar de reparación (para calcular el atraso).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `dias_estandar` | integer | sí |  |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## parametros_actas

Alertas de actas: horas de plazo para hacer el acta, días sin acta y cuántos días de OT se revisan.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | boolean | sí |  |
| `horas_gracia` | integer | sí |  |
| `dias_sin_acta` | integer | sí |  |
| `dias_historia_ot` | integer | sí |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## parametros_preventivos

Parámetros del pronóstico: ventana para el promedio de km/día, tope (bajo uso) y aviso de próximo.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | boolean | sí |  |
| `ventana_dias` | integer | sí |  |
| `tope_dias` | integer | sí |  |
| `proximo_dias` | integer | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## perdidas_insumos

Registro de pérdida de insumos por unidad y chofer.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `fecha` | date | sí |  |
| `unidad` | text | no |  |
| `solicitante` | text | no |  |
| `chofer` | text | no |  |
| `acta` | text | no |  |
| `correo` | text | no |  |
| `insumo` | text | sí |  |
| `coordinador` | text | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## piezas_entre_unidades

Piezas que se sacan de una unidad (normalmente parada) para reparar otra. Queda pendiente reponerla en la unidad de origen.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `vehiculo_origen_id` | uuid | sí |  |
| `vehiculo_destino_id` | uuid | sí |  |
| `orden_trabajo_id` | uuid | no |  |
| `pieza` | text | sí |  |
| `articulo_id` | uuid | no |  |
| `cantidad` | numeric(10,2) | sí |  |
| `motivo` | text | no |  |
| `tecnico_id` | uuid | no |  |
| `estado` | text | sí |  |
| `repuesta_en` | date | no |  |
| `repuesta_como` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## planes_mantenimiento

Planes (recetas) de mantenimiento preventivo: cada intervalo de km tiene sus tareas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `descripcion` | text | no |  |
| `intervalo_km` | numeric(12,1) | sí |  |
| `ciclo_km` | numeric(12,1) | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## planes_mantenimiento_tareas

Tareas de cada plan preventivo, con lo que toca en cada intervalo y el trabajo del tempario que les corresponde.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `plan_id` | uuid | sí |  |
| `orden` | integer | sí |  |
| `categoria` | text | sí |  |
| `descripcion` | text | sí |  |
| `intervencion_id` | uuid | no |  |
| `acciones` | jsonb | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## planes_preventivos

Plan semanal de cambios (vencidos y próximos de la semana) guardado el lunes.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `semana` | date | sí |  |
| `items` | jsonb | sí |  |
| `por` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## proveedor_invitaciones

Pedido de cotización a un proveedor (de una solicitud de compra o de un trabajo de tercero de la OT), con su cotización, avance y factura subida por el proveedor.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `proveedor_id` | uuid | sí |  |
| `solicitud_id` | uuid | no |  |
| `tercero_id` | uuid | no |  |
| `mensaje` | text | no |  |
| `fecha_limite` | date | no |  |
| `cotizacion_compra_id` | uuid | no |  |
| `cotizacion_tercero_id` | uuid | no |  |
| `avance` | text | sí |  |
| `avance_nota` | text | no |  |
| `avance_en` | timestamptz | no |  |
| `factura_numero` | text | no |  |
| `factura_fecha` | date | no |  |
| `factura_valor` | numeric(12,2) | no |  |
| `factura_xml` | text | no |  |
| `factura_ruc` | text | no |  |
| `factura_clave_acceso` | text | no |  |
| `factura_estado` | text | sí |  |
| `factura_comentario` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `tipos` | text[] | no | Tipos de línea de la SC que el proveedor puede ver y cotizar. Vacío = todas las líneas (invitaciones anteriores al 044). |
| `lineas` | uuid[] | no | Líneas de la SC que el proveedor puede ver y cotizar (marcadas por compras). Vacío = según los tipos, o todas. |

## proveedor_proformas

Proformas que el proveedor envía por su cuenta desde el portal; compras las vincula a una solicitud o a un trabajo de tercero.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `proveedor_id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `referencia` | text | no |  |
| `descripcion` | text | sí |  |
| `unidad_texto` | text | no |  |
| `items` | jsonb | sí |  |
| `iva_pct` | numeric(5,2) | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `total` | numeric(12,2) | no |  |
| `plazo_dias` | integer | no |  |
| `estado` | text | sí |  |
| `solicitud_id` | uuid | no |  |
| `tercero_id` | uuid | no |  |
| `comentario` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## proveedores

Proveedores de repuestos y talleres externos (terceros).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Razón social. |
| `ruc` | text | no | RUC. |
| `tipo` | text | sí | repuestos / taller_externo / ambos. |
| `especialidad` | text | no | Para talleres externos: mecanica / soldadura / ambas. |
| `contacto` | text | no | Persona de contacto. |
| `telefono` | text | no | Teléfono. |
| `correo` | text | no | Correo. |
| `direccion` | text | no | Dirección. |
| `observaciones` | text | no | Notas libres. |
| `activo` | boolean | sí | No = ya no se usa. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `tipo_contribuyente` | text | sí | Tipo de negocio para calcular la retención: sociedad, contribuyente especial, persona natural (obligada o no a llevar contabilidad), RIMPE emprendedor o negocio popular. |
| `concepto_retencion` | text | sí | Lo que normalmente factura: bienes o servicios (define el % de retención). |
| `dias_credito` | integer | sí | Días de crédito: la factura vence a la fecha de emisión + estos días. |
| `criticidad` | text | sí | A = crítico (pagar primero), B = normal, C = puede esperar. Se copia a sus facturas. |
| `nombre_comercial` | text | no | Nombre con el que se conoce al proveedor (ej. TRUCKING para VERGARA OTTO LUGO). Sirve para buscarlo. |
| `vende` | text[] | sí | Qué le vende al taller (repuesto, insumo, herramienta, epp, servicio, reparacion, otro). Vacío = sin clasificar: aparece para todos los tipos al invitar. |

## recorrido_hunter

Km recorridos por día y por móvil, del reporte de odómetro de Hunter. Clave del móvil como en el kardex (DP37, DC1…).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `km` | jsonb | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## registros_horas

Horas trabajadas por técnico. Base de la productividad.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `linea_trabajo_id` | uuid | sí | Línea. |
| `tecnico_id` | uuid | sí | Técnico. |
| `fecha` | date | sí | Día trabajado. |
| `horas` | numeric(10,1) | sí | Horas. |
| `nota` | text | no | Avance. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## repuestos

Catálogo de repuestos importado desde Excel del otro sistema.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | Código del sistema de origen. |
| `descripcion` | text | sí | Descripción. |
| `unidad` | text | sí | UND, GL, LT, M… |
| `categoria_gasto_id` | uuid | no | Categoría sugerida (ej. Insumos). |
| `activo` | boolean | sí | Disponible para seleccionar. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## repuestos_linea

Repuestos e insumos usados. Sin montos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `linea_trabajo_id` | uuid | sí | Línea. |
| `repuesto_id` | uuid | no | Del catálogo, si existe. |
| `codigo` | text | no | Código (copiado). |
| `descripcion` | text | sí | Descripción (copiada). |
| `cantidad` | numeric(10,2) | sí | Cantidad. |
| `unidad` | text | sí | Unidad. |
| `origen` | text | sí | bodega_s3 / orden_compra / tercero. |
| `numero_documento` | text | no | N.º de S3 u OC. |
| `categoria_gasto_id` | uuid | no | Normalmente la de la línea; Insumos para aceites, filtros, etc. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## rescate_bitacora

Bitácora del rescate que escribe el técnico: salida, llegada, diagnóstico, trabajo, solución, remolque, regreso.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `rescate_id` | uuid | sí |  |
| `tecnico_id` | uuid | no |  |
| `fecha_hora` | timestamptz | sí |  |
| `tipo` | text | sí |  |
| `texto` | text | sí |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## rescate_repuestos

Repuestos que bodega despacha al rescate. Al liquidar: lo usado queda como costo de la unidad y lo no usado vuelve al kardex.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `rescate_id` | uuid | sí |  |
| `articulo_id` | uuid | sí |  |
| `cantidad` | numeric(14,3) | sí |  |
| `tecnico_id` | uuid | no |  |
| `costo_unitario` | numeric(14,4) | sí |  |
| `movimiento_id` | uuid | no |  |
| `usado` | numeric(14,3) | no |  |
| `devuelto` | numeric(14,3) | sí |  |
| `devolucion_movimiento_id` | uuid | no |  |
| `liquidado_en` | timestamptz | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## rescate_tecnicos

Técnicos asignados al rescate y sus horas reales (no suman a la producción estándar).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `rescate_id` | uuid | sí |  |
| `tecnico_id` | uuid | sí |  |
| `horas` | numeric(6,2) | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## rescates

Orden de rescate de una unidad en ruta (RC-año-número): técnicos asignados, bitácora, repuestos llevados y liquidación.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `vehiculo_id` | uuid | sí |  |
| `conductor_id` | uuid | no |  |
| `fecha_reporte` | timestamptz | sí |  |
| `ubicacion` | text | sí |  |
| `falla_reportada` | text | sí |  |
| `prioridad` | text | sí |  |
| `vehiculo_apoyo` | text | no |  |
| `estado` | text | sí | asignado → en_curso → resuelto_en_ruta / requiere_taller → cerrado. |
| `resultado` | text | no |  |
| `cerrado_en` | timestamptz | no |  |
| `cerrado_por` | uuid | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## respaldos

Historial de respaldos semanales y manuales.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `tipo` | text | sí | semanal / manual. |
| `fecha_hora` | timestamptz | sí | Inicio del respaldo. |
| `destino` | text | sí | google_drive / descarga. |
| `nombre_archivo` | text | no | Ej.: respaldo_2026-10-19.sql.gz |
| `bytes` | bigint | no | Tamaño. |
| `estado` | text | sí | ok / error. |
| `detalle` | text | no | Mensaje de error si lo hubo. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## retenciones_config

Porcentajes de retención en la fuente (renta, sobre la base) y de IVA (sobre el IVA) por tipo de proveedor y concepto. VALIDAR CON CONTABILIDAD.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tipo_contribuyente` | text | sí |  |
| `concepto` | text | sí |  |
| `renta_pct` | numeric(5,2) | sí |  |
| `iva_pct` | numeric(5,2) | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## saldo_inicial

Conteo oficial del 1 de agosto de 2026: línea base del control. Bloqueado; solo lo escribe la importación.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `id_kardex` | text | no |  |
| `articulo_id` | uuid | sí |  |
| `codigo` | text | no |  |
| `nombre` | text | no |  |
| `tipo` | text | no |  |
| `saldo_sistema` | numeric(14,3) | no |  |
| `conteo_fisico` | numeric(14,3) | sí |  |
| `observacion` | text | no |  |
| `costo` | numeric | no |  |
| `criterio` | text | no |  |
| `nota` | text | no |  |
| `fecha_creacion` | date | no |  |
| `conteo_steven` | numeric(14,3) | no |  |
| `importacion_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## sid_config

Conexión con SID (073): activo, desde qué fecha entran turnos y resultado de la última consulta.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | integer | sí |  |
| `activo` | boolean | sí |  |
| `desde` | timestamptz | no |  |
| `ultimo_server_time` | text | no |  |
| `ultimo_intento` | timestamptz | no |  |
| `ultimo_ok` | timestamptz | no |  |
| `ultimo_error` | text | no |  |
| `ultimo_error_en` | timestamptz | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `origenes` | text[] | sí | Tipos de solicitud de SID (origen_solicitud) que entran al taller. Por defecto solo COORDINADOR = turnos (095). |

## sid_eventos

Cola de avisos del taller a SID (073): vincular, aprobar, rechazar, iniciar, fase, finalizar. Cloudflare (/api/sid) los manda en orden por turno; los errores se reintentan (hasta 8 veces).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | bigint | sí |  |
| `turno_id` | uuid | sí |  |
| `sid_id` | integer | sí |  |
| `accion` | text | sí |  |
| `cuerpo` | jsonb | sí |  |
| `estado` | text | sí |  |
| `intentos` | integer | sí |  |
| `tomado_en` | timestamptz | no |  |
| `enviado_en` | timestamptz | no |  |
| `http` | integer | no |  |
| `respuesta` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |

## sid_turnos

Solicitudes de flota (073): turnos del sistema SID (inspección visual reprobada, coordinador). nuevo → programado (SID avisa al chofer) o rechazado → en_ot (OT abierta con las fallas en Solicitud del chofer) → cerrado al entregar.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `sid_id` | integer | sí |  |
| `origen` | text | sí |  |
| `origen_texto` | text | no |  |
| `prioridad` | text | no |  |
| `motivo` | text | no |  |
| `fecha_solicitud` | timestamptz | no |  |
| `movil_codigo` | text | no |  |
| `movil_placa` | text | no |  |
| `vehiculo_id` | uuid | no |  |
| `chofer_nombre` | text | no |  |
| `chofer_telefono` | text | no |  |
| `conductor_id` | uuid | no |  |
| `solicitante` | text | no |  |
| `puntaje` | integer | no |  |
| `km_inspeccion` | numeric | no |  |
| `fallas` | text[] | sí |  |
| `fallas_conductor` | text[] | sí |  |
| `accesorios` | text | no |  |
| `fotos` | jsonb | sí |  |
| `estado_sid` | text | no |  |
| `fase_sid` | text | no |  |
| `estado` | text | sí |  |
| `hora_programada` | timestamptz | no |  |
| `programado_por` | uuid | no |  |
| `programado_en` | timestamptz | no |  |
| `observacion` | text | no |  |
| `rechazo_motivo` | text | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `datos` | jsonb | no |  |
| `recibido_en` | timestamptz | sí |  |
| `actualizado_sid_en` | timestamptz | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `turno` | text | sí | Turno en que se programó la llegada: dia o noche (076). |
| `reagendado_veces` | integer | sí | Cuántas veces el turno programado se pasó a otro día (090). |
| `reagendado_en` | timestamptz | no | Cuándo se pasó a otro día por última vez (090). |
| `hora_anterior` | timestamptz | no | Hora que tenía antes del último cambio de día (090). |
| `acta_resuelta_en` | timestamptz | no | Cuándo el controlista marcó a mano la solicitud de acta como atendida (091). |
| `acta_resuelta_por` | uuid | no |  |
| `acta_nota` | text | no | Nota del controlista al marcar la solicitud de acta como atendida (091). |

## sistemas

Sistemas o componentes de cada taller. Cada uno es una cápsula en los ambientes Mecánica y Soldadura.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `nombre` | text | sí | Motor, Caja, Corona, Embrague, Frenos, Suspensión, Dirección, Eléctrico, Llantas, Carrocería, Plataforma, Lavado, Otros. |
| `categoria_preventivo_id` | uuid | no | Categoría automática cuando el trabajo es preventivo. |
| `categoria_correctivo_id` | uuid | no | Categoría automática cuando es correctivo. |
| `orden` | integer | sí | Orden en listas. |
| `activo` | boolean | sí | Visible. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `taller` | text | sí | mecanica / soldadura. |
| `icono` | text | no | Ícono de la cápsula (nombre de Font Awesome, ej. fa-gears). |
| `descripcion` | text | no | Ayuda breve que se muestra en la cápsula. |
| `aplica_complejidad` | boolean | sí | Sí = sus trabajos se multiplican por la complejidad (leve, moderado, grave). Ej.: Tanque de lixiviados no. |
| `equipo` | text | sí | Tempario al que pertenece la cápsula: camion (camiones, plataformas, cabezales…) o montacargas (067). |

## sistemas_preventivos

Sistemas del registro de componentes y pronóstico del kardex, con sus intervalos. Son los “intervalos preventivos” de Parámetros.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | Código corto: aceite, caja, embrague, frenos, llantas, radiador, inyeccion, baterias. |
| `nombre` | text | sí | Nombre visible. |
| `modo` | text | sí | km (por kilometraje) / dias (por tiempo) / falla (frecuencia de daños). |
| `intervalo_cabezal` | numeric(10,1) | no | Intervalo para cabezales (DC): km si el modo es km, días si es dias. |
| `intervalo_plataforma` | numeric(10,1) | no | Intervalo para plataformas (DP/DR). |
| `intervalo_montacarga` | numeric(10,1) | no | Intervalo para montacargas (0 = se calcula por tiempo, no tienen km en Hunter). |
| `dias_sin_km` | integer | no | Días que se usan cuando la unidad no tiene km de Hunter. |
| `pct_prematuro` | integer | sí | Se marca prematuro si el cambio se hizo antes de este % del intervalo (0 = no medir). |
| `registro_automatico` | boolean | sí | Sí = todo despacho con estas palabras cuenta como cambio sin confirmar. |
| `incluye` | text | no | Sugerir como cambio si el artículo incluye estas palabras (separadas por coma). |
| `excluye` | text | no | …y no incluye estas palabras. |
| `km_incluye` | text | no | Registro automático por km: el artículo incluye estas palabras y la salida trae km. |
| `km_excluye` | text | no | …y no incluye estas palabras. |
| `motivos_falla` | text | no | Motivos que cuentan como falla y no como desgaste (llantas). |
| `orden` | integer | sí | Orden en las listas. |
| `activo` | boolean | sí | No = ya no se usa. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## soldadura_articulos

101: artículos del kardex de la bodega de soldadura, con códigos propios. articulo_matriz_id = su par en el kardex de bodega matriz (para transferencias y devoluciones).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `codigo` | text | sí |  |
| `nombre` | text | sí |  |
| `tipo` | text | sí |  |
| `unidad` | text | sí |  |
| `articulo_matriz_id` | uuid | no |  |
| `costo` | numeric(14,4) | sí | Costo promedio ponderado: se recalcula con cada entrada que trae costo. |
| `minimo` | numeric(14,3) | no |  |
| `inhabilitado` | boolean | sí |  |
| `inhabilitado_motivo` | text | no |  |
| `creado_en` | timestamp with time zone | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamp with time zone | no |  |
| `actualizado_por` | uuid | no |  |

## soldadura_movimientos

101: kardex de la bodega de soldadura. Entradas: saldo inicial, transferencia de bodega matriz, compra, ingreso manual, ajuste, devolución desde una OT. Salidas: despacho a OT, consumo general, devolución a bodega matriz o al proveedor, ajuste.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `fecha` | date | sí |  |
| `articulo_id` | uuid | sí |  |
| `entrada` | numeric(14,3) | sí |  |
| `salida` | numeric(14,3) | sí |  |
| `origen` | text | sí |  |
| `costo_unitario` | numeric(14,4) | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `trabajo_id` | uuid | no |  |
| `tecnico_id` | uuid | no |  |
| `despacho_id` | uuid | no | En una devolución desde la OT: el despacho que se devuelve (toma su costo). |
| `movimiento_matriz_id` | uuid | no | Transferencia o devolución a bodega matriz: el movimiento en el kardex de bodega matriz. |
| `documento` | text | no |  |
| `proveedor` | text | no |  |
| `observacion` | text | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamp with time zone | no |  |
| `creado_en` | timestamp with time zone | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamp with time zone | no |  |
| `actualizado_por` | uuid | no |  |

## tablero_costo_km

Datos del tablero Costo de mantenimiento vs km (JSON comprimido con gzip, en base64). Solo el maestro, por costo_km_leer y costo_km_guardar.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | integer | sí |  |
| `datos_gz` | text | sí |  |
| `bytes` | integer | no |  |
| `actualizado_en` | timestamptz | sí |  |
| `actualizado_por` | uuid | no |  |

## tarifas_tecnico

Tarifa interna por hora de cada técnico, con su fecha de vigencia. Solo la ve quien tiene el permiso ver_costos.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `tecnico_id` | uuid | sí | Técnico. |
| `tarifa_hora` | numeric(10,2) | sí | Costo interno por hora (USD). |
| `vigente_desde` | date | sí | Desde qué fecha rige esta tarifa. |
| `observacion` | text | no | Motivo del cambio de tarifa. |
| `anulado` | boolean | sí | Sí = registro anulado (no se borra). |
| `anulado_motivo` | text | no | Motivo de la anulación (obligatorio al anular). |
| `anulado_por` | uuid | no | Usuario que anuló. |
| `anulado_en` | timestamptz | no | Fecha y hora de la anulación. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## tareas_reloj

Reloj interno de tareas automáticas (106): cuándo corrió por última vez cada una (`alertas_actas` cada 15 min dentro de la sincronización de flota, `cuadrilla_regla_dias` cada 10 min cuando la llama el servidor). Sin bitácora a propósito (sería más escritura). Solo la usa la función `_toca_tarea(tarea, intervalo)`.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `tarea` | text | sí | Nombre de la tarea |
| `ultima` | timestamptz | sí | Última vez que corrió |

## tecnicos

Personal que ejecuta trabajos, con o sin usuario propio.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `usuario_id` | uuid | no | Si el técnico ingresa al sistema. |
| `nombres` | text | sí | Nombre completo. |
| `cedula` | text | no | Cédula. |
| `telefono` | text | no | Celular. |
| `area_taller_id` | uuid | no | Área anterior (Fase 1 antigua). Se reemplaza por especialidad. |
| `activo` | boolean | sí | Disponible para asignar. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `codigo` | text | sí | Código corto del técnico (ej. T01). Aparece en sus observaciones y en la producción. |
| `especialidad` | text | no | mecanica / soldadura / ambas. |
| `cargo` | text | no | Cargo (ej. mecánico A, soldador, ayudante). |
| `jornada_horas` | numeric(4,1) | sí | Horas de trabajo por día. Base de las horas disponibles. |
| `fecha_ingreso` | date | no | Fecha de ingreso a la empresa (para el saldo de vacaciones). |
| `contacto_emergencia` | text | no | Contacto autorizado para emergencias. Lo puede editar el propio técnico. |
| `turno_id` | uuid | no | Turno base de lunes a viernes (diurno o nocturno). Sábado y domingo se marca en la asistencia del día. |
| `saldo_vacaciones_inicial` | numeric(6,2) | no | Días de vacaciones pendientes a la fecha de arranque (saldo_vacaciones_fecha). Desde ahí el sistema suma 15 días por año y resta lo tomado. |
| `saldo_vacaciones_fecha` | date | no |  |
| `saldo_libres_inicial` | numeric(6,2) | no | Días libres a favor (feriados trabajados) a la fecha de arranque. |
| `tipo_personal` | text | sí | tecnico = trabaja en las OT (producción, nómina del taller) / administrativo = personal de apoyo: solo asistencia, vacaciones, libres y horas extras. |

| `supervisor_titular` | boolean | sí | 133: supervisor de taller titular; cuando está libre, quien lo reemplaza cuenta al 100 %. |
| `en_nomina` | boolean | sí | 137: la persona entra en la nómina del taller (operativa si es técnico, administrativa si es administrativo). |
## tecnicos_nomina

Esquema de pago variable de cada técnico (solo el maestro lo ve): base, bonos por piso, incentivo nocturno.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tecnico_id` | uuid | sí |  |
| `sueldo_base` | numeric(10,2) | sí |  |
| `bono_piso0` | numeric(10,2) | sí | Bonificación al llegar al PISO 0 (indicador ≥ 100 %). |
| `bono_piso1` | numeric(10,2) | sí | Se suma al piso 0 al llegar al PISO 1 (≥ 120 %). |
| `bono_piso2` | numeric(10,2) | sí | Se suma a los pisos 0 y 1 al llegar al PISO 2 (≥ 150 %). |
| `incentivo_noche` | numeric(10,2) | sí |  |
| `aplica_bono` | boolean | sí | No = solo base (no aplica el pago por producción). |
| `acta_herramientas` | date | no |  |
| `observacion` | text | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## tipos_vehiculo

Cabezal, plataforma, recolector, montacargas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `prefijo_codigo` | text | sí | DC, DP, DR, MC. |
| `nombre` | text | sí | Cabezal, Plataforma, Recolector, Montacargas. |
| `unidad_medida` | text | sí | km / horas. |
| `diagrama` | text | sí | Nombre del dibujo usado para marcar daños. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## unidades_medida

133: unidades de medida para artículos, solicitudes de compra e insumos (Maestros → Unidades de medida). No se borran: se desactivan.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | Código corto que sale en la solicitud (UND, LT, GL, KG, M, M2…). Único sin importar mayúsculas. |
| `nombre` | text | sí | Nombre (Unidad, Litro, Kilogramo…). |
| `activo` | boolean | sí | Solo las activas se pueden elegir. |
| `orden` | integer | sí | Orden en la lista. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |

## turnos

Turnos de trabajo: hora de inicio y fin (si termina antes de empezar, cruza la medianoche), descanso y días de la semana (1 = lunes … 7 = domingo).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `hora_inicio` | time without time zone | sí |  |
| `hora_fin` | time without time zone | sí |  |
| `descanso_min` | integer | sí |  |
| `dias` | integer[] | sí |  |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## usuarios

Personas que ingresan al sistema (unas 15).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | El mismo identificador que tiene en el sistema de inicio de sesión. |
| `nombre_completo` | text | sí | Nombre y apellido. |
| `correo` | text | sí | Correo con el que ingresa. |
| `rol` | text | sí | maestro / gerente (todo menos Maestros, usuarios y parámetros) / supervisor / bodega / tecnico / compras / controlista / proveedor / lider_taller / ventas / coordinador_flota (solo consulta) / operador_montacargas / supervisor_montacargas / jefe_montacargas / analista (analista de información: solo el tablero de costo por km y su reporte de OC y S3) / solumar (administrativo Solumar: ve y revisa las revisiones 360 de montacargas). |
| `telefono` | text | no | Celular. |
| `activo` | boolean | sí | Si está en no, no puede ingresar. Nunca se borra. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `permisos_extra` | text[] | sí | Permisos sumados a la persona además de su rol: bodega, aprobar_ajustes, gestion_personal, ver_costos, editar_catalogos. |
| `proveedor_id` | uuid | no | Solo para el rol proveedor: a qué proveedor de Maestros representa. |
| `taller` | text | no | Solo para el líder de taller: mecanica o soldadura. |
| `clave_cambiada_en` | timestamptz | no | Última vez que se cambió la contraseña (no se guarda la contraseña). |
| `clave_cambiada_por` | text | no | maestro = la puso el maestro; usuario = la cambió la propia persona. |

## vehiculos

La flota.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí | Identificador único universal (UUID). |
| `codigo` | text | sí | Código interno: DC001, DP176. |
| `placa` | text | no | Placa: GSA-4512. Vacía en montacargas. |
| `tipo_vehiculo_id` | uuid | sí | Tipo. |
| `configuracion_ejes_id` | uuid | no | Configuración de ejes. |
| `marca` | text | no | Hino, Volvo, Kenworth… |
| `modelo` | text | no | Modelo. |
| `anio` | integer | no | Año de fabricación. |
| `numero_chasis` | text | no | VIN o chasis. |
| `numero_motor` | text | no | N.º de motor. |
| `color` | text | no | Color. |
| `conductor_asignado_id` | uuid | no | Conductor habitual. |
| `lectura_actual` | numeric(10,1) | sí | Último km u horómetro confirmado. |
| `lectura_actual_fecha` | timestamptz | no | Fecha de esa lectura. |
| `estado` | text | sí | activo (con chofer, en operación) / disponible (revisada por la cuadrilla, lista para asignación) / parado / venta / tramite. |
| `observaciones` | text | no | Notas. |
| `creado_en` | timestamptz | sí | Fecha y hora de creación. |
| `creado_por` | uuid | no | Usuario que creó el registro. |
| `actualizado_en` | timestamptz | no | Fecha y hora de la última modificación. |
| `actualizado_por` | uuid | no | Usuario que hizo la última modificación. |
| `nombre_hunter` | text | no | Nombre de la columna de esta unidad en el reporte de odómetro de Hunter (ej. DC001--GBP1502). Sirve para cargar los km diarios. |
| `estado_desde` | date | no | Fecha desde la que el vehículo está en el estado actual. |
| `propiedad` | text | sí | propio / rentado (unidad rentada a un cliente). |
| `cliente_id` | uuid | no | Cliente al que está rentada la unidad (obligatorio si es rentada). |
| `centro_costo_id` | uuid | no | Centro de costo del gasto. Las rentadas van siempre al centro de clientes (MNTOPL3RAS). |
| `fecha_ingreso_flota` | date | no | Mes y año en que la unidad ingresó a la flota (día 1). Sirve para calcular la edad. |
| `tonelaje` | numeric(6,2) | no | Capacidad de carga en toneladas. |
| `capacidad_bines` | integer | no | Capacidad en bines (contenedores). |
| `externo_id` | integer | no | Id de la unidad en el sistema de flota de la empresa (sincronización). |
| `estado_flota` | text | no |  |
| `estado_flota_label` | text | no | Estado según el sistema de flota (CHOFER LIBRE, EN CAMARONERA, TALLER PARADO…). Informativo: el estado del taller es "estado". |
| `observaciones_flota` | text | no |  |
| `es_fga` | boolean | no |  |
| `tiene_rastreo` | boolean | no |  |
| `asignado_logistica` | boolean | no |  |
| `tipo_combustible` | text | no |  |
| `turno_hoy` | jsonb | no | Asignación del día según el sistema de flota (cliente, camaronera, destino, bines). |
| `sincronizado_en` | timestamptz | no |  |
| `proximo_aceite_motor` | numeric(12,1) | no | Último próximo cambio de aceite de motor anotado en un acta (km u horas). |
| `proximo_aceite_motor_acta` | text | no | Número del acta donde se anotó el próximo cambio de aceite de motor. |
| `proximo_aceite_motor_en` | timestamptz | no | Fecha del acta donde se anotó el próximo cambio de aceite de motor. |
| `proximo_aceite_caja` | numeric(12,1) | no | Último próximo cambio de aceite de caja y corona anotado en un acta (km u horas). |
| `proximo_aceite_caja_acta` | text | no | Número del acta donde se anotó el próximo cambio de aceite de caja y corona. |
| `proximo_aceite_caja_en` | timestamptz | no | Fecha del acta donde se anotó el próximo cambio de aceite de caja y corona. |
| `conductor_cambio_en` | timestamptz | no |  |
| `fuera_cuadrilla` | boolean | sí | true = no es de la empresa (o es de prueba): no sale en el tablero de camiones de la cuadrilla ni le aplica la regla de los días sin chofer. |
| `fuera_cuadrilla_motivo` | text | no | Por qué se sacó del tablero de la cuadrilla. |
| `fuera_cuadrilla_en` | timestamptz | no | Cuándo se sacó (o se volvió a poner) en el tablero de la cuadrilla. |
| `fuera_cuadrilla_por` | uuid | no | Quién la sacó (o la volvió a poner) en el tablero de la cuadrilla. |
| `conductor_flota_id` | uuid | no | 103: último chofer que trajo la sincronización de flota. La sincronización cambia el chofer de la unidad solo si el sistema de flota trae uno distinto a este (así no deshace el acta de entrega o recepción hecha en el taller). |

## ventas_cotizacion_ediciones

Historial de ediciones que hizo el maestro a cotizaciones de venta ya enviadas o aceptadas.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `cotizacion_id` | uuid | sí |  |
| `estado` | text | sí |  |
| `motivo` | text | sí |  |
| `total_antes` | numeric(12,2) | no |  |
| `total_despues` | numeric(12,2) | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ventas_cotizacion_lineas

Líneas: repuesto del kardex, trabajo del catálogo (horas × costo hora) o línea libre. El costo queda fijo al cotizar.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `cotizacion_id` | uuid | sí |  |
| `orden` | integer | sí |  |
| `tipo` | text | sí |  |
| `articulo_id` | uuid | no |  |
| `intervencion_id` | uuid | no |  |
| `linea_venta_id` | uuid | no |  |
| `descripcion` | text | sí |  |
| `cantidad` | numeric(12,3) | sí |  |
| `horas` | numeric(8,2) | no |  |
| `costo_unitario` | numeric(12,4) | sí |  |
| `precio_lista` | numeric(12,2) | sí |  |
| `precio_minimo` | numeric(12,2) | sí | Precio con el margen mínimo de la línea: el descuento no puede bajar de aquí. |
| `descuento_pct` | numeric(5,2) | sí |  |
| `precio_unitario` | numeric(12,2) | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |

## ventas_cotizaciones

Cotizaciones de servicios de mantenimiento a clientes externos. borrador → (si hay descuento) por_aprobar → enviada → aceptada / rechazada → facturada (en Alpwin).

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `numero` | text | no |  |
| `fecha` | date | sí |  |
| `cliente_id` | uuid | sí |  |
| `vehiculo_id` | uuid | no |  |
| `vehiculo_texto` | text | no |  |
| `contacto` | text | no |  |
| `validez_hasta` | date | no |  |
| `estado` | text | sí |  |
| `condiciones` | text | no |  |
| `observacion` | text | no |  |
| `iva_pct` | numeric(5,2) | sí |  |
| `subtotal_lista` | numeric(12,2) | sí |  |
| `descuento` | numeric(12,2) | sí |  |
| `subtotal` | numeric(12,2) | sí |  |
| `iva` | numeric(12,2) | sí |  |
| `total` | numeric(12,2) | sí |  |
| `costo` | numeric(12,2) | sí | Costo total de la cotización (solo lo ven quienes ven costos). |
| `con_descuento` | boolean | sí |  |
| `aprobado_por` | uuid | no |  |
| `aprobado_en` | timestamptz | no |  |
| `comentario_aprobacion` | text | no |  |
| `enviada_en` | timestamptz | no |  |
| `respuesta_en` | timestamptz | no |  |
| `motivo_rechazo` | text | no |  |
| `orden_trabajo_id` | uuid | no |  |
| `factura_numero` | text | no |  |
| `factura_fecha` | date | no |  |
| `vendedor_id` | uuid | no |  |
| `anulado` | boolean | sí |  |
| `anulado_motivo` | text | no |  |
| `anulado_por` | uuid | no |  |
| `anulado_en` | timestamptz | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
| `guia_syscompsa` | text | no | Número de guía del Syscompsa con el que se cierra la venta (al ponerla queda FINALIZADA). Una guía puede estar en varias ventas (070). |
| `correo_descuento` | text | no | Correo al que se reportó la venta para el descuento. |
| `finalizada_en` | timestamptz | no |  |
| `finalizada_por` | uuid | no |  |
| `tarifa_id` | uuid | no |  |
| `sin_iva` | boolean | sí | Proforma sin IVA (063): el IVA queda en 0 aunque se edite. Se marca con iva_cotizacion_venta. |
| `sin_iva_motivo` | text | no | Por qué se quitó el IVA (cliente exento, exportación…). |
| `correo_referencia` | text | no | Asunto del correo con que se reportó la venta para el descuento, o el enlace a ese correo (se pide al finalizar). |

## ventas_tarifa_margenes

Margen propio de una línea en una tarifa. Vacío = el margen general de la línea.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `tarifa_id` | uuid | sí |  |
| `linea_venta_id` | uuid | sí |  |
| `margen_objetivo` | numeric(5,2) | no |  |
| `margen_minimo` | numeric(5,2) | no |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |

## ventas_tarifas

Tarifas de venta por tipo de cliente: precio de la hora de mano de obra (ya con ganancia) y márgenes propios por línea.

| Campo | Tipo | Obligatorio | Significado |
|---|---|---|---|
| `id` | uuid | sí |  |
| `nombre` | text | sí |  |
| `precio_hora_mecanica` | numeric(10,2) | sí |  |
| `precio_hora_soldadura` | numeric(10,2) | sí |  |
| `por_defecto` | boolean | sí |  |
| `observacion` | text | no |  |
| `orden` | integer | sí |  |
| `activo` | boolean | sí |  |
| `creado_en` | timestamptz | sí |  |
| `creado_por` | uuid | no |  |
| `actualizado_en` | timestamptz | no |  |
| `actualizado_por` | uuid | no |  |
