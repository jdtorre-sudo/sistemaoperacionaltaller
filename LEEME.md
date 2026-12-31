# Taller Distrilógico · Sistema de Gestión del Taller

Sistema web del taller de la flota Distrilógico (mecánica y soldadura). Funciona en Chrome en PC, tablet y celular, y se instala como app. La especificación completa está en [`referencias/especificacion_v1.md`](referencias/especificacion_v1.md) y el diseño copia las maquetas de [`referencias/`](referencias/).

**Fase 1: login, roles y permisos + Maestros**
- **Cuatro roles** con permisos aplicados en la base de datos: Maestro, Supervisor (asesor de servicios / jefe de patio), Bodega y Técnico.
- **Permisos extra** que se suman a una persona: bodega, aprobar ajustes, gestión de personal, ver costos y editar catálogos.
- **Maestros:** usuarios, técnicos (con tarifas aparte, solo para quien ve costos), choferes, vehículos (propios o rentados a clientes, centro de costo, edad, estados con fechas de parada, nombre en Hunter), clientes, centros de costo, catálogo de trabajos de soldadura y de mecánica en cápsulas, complejidad, intervalos preventivos del kardex, proveedores, listas (las del taller y las del kardex), checklist de recepción, parámetros y la clave de aprobación de ajustes.
- **Perfil del técnico:** ve sus datos y edita solo su teléfono y su contacto de emergencia.

**Fase 2 (esta versión): OT por segmentos + ambientes Mecánica y Soldadura + observaciones de técnicos**
- **Órdenes de trabajo:** lista con búsqueda y la OT completa por segmentos plegables, cada uno con su estado:
  1. vehículo y recepción (chofer, km u horómetro, combustible, checklist, daños y fotos);
  2. solicitud del chofer (cada línea: atendida, no realizada o descartada);
  3. hallazgos (se aprueban o descartan; indicador de % de hallazgos);
  4. trabajos de mecánica y 5. trabajos de soldadura (estado, origen, causa, material, fotos antes/después, observación del supervisor);
  8. observaciones de técnicos (solo los asignados; no se editan ni se borran).
  Los segmentos 6 (repuestos) y 7 (terceros) llegan en las fases 3 y 4.
- **Ambientes Soldadura y Mecánica:** el flujo de la maqueta del coordinador. Cápsulas → elemento → intervención con horas → cantidad, complejidad, técnicos con **reparto de horas** (partes iguales o el que diga el supervisor), origen y causa; "Inspeccionado OK", novedades (imprevistos con aprobación y trabajos no realizados) y tabla resumen.
- **Trabajos asignados** para el técnico (sin botón "Completar": lo escribe en su observación y el supervisor marca el trabajo terminado).
- **Fotos** en Cloudflare R2 (plan gratis de 10 GB).
- Los demás módulos aparecen en el menú con la marca "Fase N" y una explicación de lo que traerán.
- Exportación completa, respaldo semanal a Google Drive y bitácora de auditoría.

Todo usa planes **gratuitos permanentes**: Supabase, Cloudflare Pages, GitHub y Google Drive. No se pide tarjeta en ninguno.

> **¿Ya tenía instalada la versión anterior (actas y OT)?** Vea la sección [Actualizar una base que ya está en uso](#actualizar-una-base-que-ya-está-en-uso). No hay que reinstalar nada ni se pierden datos.

---

## Índice

1. [Qué hay en esta carpeta](#1-qué-hay-en-esta-carpeta)
2. [Instalación paso a paso (una sola vez)](#2-instalación-paso-a-paso-una-sola-vez)
3. [Probar la Fase 1](#3-probar-la-fase-1) · [Fase 2](#3b-probar-la-fase-2) · [Fase 3a](#3c-probar-la-entrega-3a-inventarios) · [Fase 3b](#3d-probar-la-entrega-3b-bodega-y-repuestos-en-la-ot) · [Fase 3c](#3e-probar-la-entrega-3c-resto-del-kardex) · [Fase 4](#3f-probar-la-fase-4-terceros-calidad-acta-y-cierre) · [Fase 5](#3g-probar-la-fase-5-gestión-de-personal) · [Fase 6](#3h-probar-la-fase-6-tableros-portal-del-técnico-y-contactos) · [Fase 7](#3i-probar-la-fase-7-compras) · [Fase 8](#3j-probar-la-fase-8-actas-de-unidades-y-llantas) · [Fase 9](#3k-probar-la-fase-9-rescates-proveedores-y-ajustes) · [Fase 10](#3l-probar-la-fase-10-caja-chica) · [Fase 11](#3m-probar-la-fase-11-líder-de-taller-bodega-de-soldadura-y-nómina) · [Fase 12](#3n-probar-la-fase-12-ventas-flota-cuadrilla-y-cartera) · [Fase 13](#3q-probar-la-fase-13-cuánto-comprar-y-ficha-técnica) · [Fricción](#3r-probar-el-taller-de-fricción)
4. [Uso diario](#4-uso-diario)
5. [Respaldos y cómo restaurar](#5-respaldos-y-cómo-restaurar)
6. [Migrar a otro servidor o sistema](#6-migrar-a-otro-servidor-o-sistema)
7. [Pasar todo a otra persona o cuenta](#7-pasar-todo-a-otra-persona-o-cuenta)
8. [Límites del plan gratis](#8-límites-del-plan-gratis)
9. [Solución de problemas](#9-solución-de-problemas)
10. [Notas técnicas](#10-notas-técnicas-para-quien-mantenga-el-sistema)

---

## 1. Qué hay en esta carpeta

| Carpeta / archivo | Para qué sirve |
|---|---|
| `base_de_datos/INSTALAR_TODO.sql` | Crea toda la base de datos. Se pega una sola vez en Supabase. |
| `base_de_datos/900_datos_ejemplo.sql` | Vehículos, conductores, técnicos y repuestos **de ejemplo** (DC001, DP176…). Opcional. |
| `base_de_datos/001…006_*.sql` | Las mismas instrucciones de `INSTALAR_TODO.sql`, separadas por tema. |
| `src/` | El código de la aplicación (pantallas). |
| `functions/api/` | Funciones pequeñas que corren en Cloudflare: crear usuarios, pedir un respaldo y guardar/mostrar fotos (R2). |
| `.github/workflows/` | Tareas automáticas: mantener activa la base cada día y respaldar cada domingo. |
| `herramientas/google_drive_respaldo.gs` | Script que recibe los respaldos en su Google Drive. |
| `docs/DICCIONARIO_DATOS.md` | Qué significa cada tabla y cada campo. |
| `docs/diseno.html` | Diseño de la versión anterior (solo como historia). |
| `referencias/` | Especificación vigente y las 3 maquetas que definen cómo se ve y se usa el sistema. |
| `pruebas/` | Pruebas automáticas que se usaron para verificar el sistema. |
| `public/logo.png` | Logo que sale en los PDF. **Reemplácelo por el logo real** con el mismo nombre. |

---

## 2. Instalación paso a paso (una sola vez)

Tiempo aproximado: **1 a 2 horas**. Use una computadora con Chrome. Todas las cuentas se crean con su Gmail (**juandiegotorresotomayor@gmail.com**).

> **Consejo:** abra un documento de notas (Bloc de notas o Google Keep) y vaya copiando ahí cada clave o dirección que se indica con 📋. Las va a necesitar en los pasos siguientes. **No comparta esas notas con nadie.**

### Paso 1 · GitHub (donde se guarda el código)

1. Entre a **https://github.com/signup**.
2. Cree la cuenta con su Gmail. Le enviarán un código al correo para confirmar.
3. Ya dentro, arriba a la derecha toque **+** y luego **New repository**.
4. Complete:
   - **Repository name:** `taller-distrilogico`
   - Marque **Private** (privado).
   - No marque ninguna otra casilla (ni README ni .gitignore).
5. Toque **Create repository**.
6. 📋 Anote su usuario de GitHub y el nombre del repositorio, por ejemplo `juandiegotorres/taller-distrilogico`.
7. **Avíseme ese nombre en el chat** y yo subo el código. Si prefiere subirlo usted:
   - Descomprima el ZIP del proyecto.
   - En la página del repositorio toque **uploading an existing file**.
   - Arrastre **todo el contenido** de la carpeta (no la carpeta misma).
   - Toque **Commit changes**.

### Paso 2 · Supabase (la base de datos y los usuarios)

**2.1 Crear el proyecto**
1. Entre a **https://supabase.com** → **Start your project** → **Continue with GitHub**. Así usa la cuenta del paso 1.
2. Toque **New project** y complete:
   - **Name:** `taller-distrilogico`
   - **Database Password:** toque **Generate a password**. 📋 **Cópiela y guárdela**: es la clave maestra de la base.
   - **Region:** *East US (North Virginia)*. Es la más rápida desde Ecuador.
   - **Plan:** Free.
3. Toque **Create new project** y espere 1 a 2 minutos.

**2.2 Crear las tablas**
1. En el menú de la izquierda abra **SQL Editor** y luego **New query**.
2. Abra el archivo `base_de_datos/INSTALAR_TODO.sql`. En GitHub se abre el archivo y se toca el botón **Raw**.
3. Seleccione todo (Ctrl+A), cópielo (Ctrl+C) y péguelo en el editor de Supabase (Ctrl+V).
4. Toque **Run**. Debe decir **Success. No rows returned**.
5. **Solo si quiere datos de ejemplo:** abra otra **New query**, pegue `base_de_datos/900_datos_ejemplo.sql` y toque **Run**.

**2.3 Cerrar el registro libre**
Así nadie de afuera puede crearse una cuenta.
1. Vaya a **Authentication** → **Sign In / Providers**. En algunas versiones está en **Authentication → Settings**.
2. **Desactive** la opción **Allow new users to sign up**.
3. En **Email**, desactive **Confirm email**.
4. Guarde.

> Aunque alguien lograra registrarse, su usuario nace **inactivo** y sin permisos. Solo el maestro puede activarlo.

**2.4 Crear su usuario de maestro (administrador)**
1. Vaya a **Authentication** → **Users** → **Add user** → **Create new user**.
2. Complete:
   - **Email:** `admin@taller.local`. Para ingresar a la app solo escribirá `admin`.
   - **Password:** una contraseña segura. 📋 Anótela.
   - Marque **Auto Confirm User**.
3. Toque **Create user**.
4. Vuelva a **SQL Editor** → **New query**, pegue lo siguiente y toque **Run**:
   ```sql
   update usuarios set rol = 'maestro', activo = true, nombre_completo = 'Juan Diego Torres'
   where correo = 'admin@taller.local';
   ```

**2.5 Copiar las claves de conexión**
1. Vaya a **Project Settings** (el engranaje) → **API Keys** (o **Data API**).
2. 📋 Anote estos tres datos:
   - **Project URL**, por ejemplo `https://abcdxyz.supabase.co`.
   - **Publishable key**. En la pestaña *Legacy* se llama **anon public**.
   - **Secret key**. En la pestaña *Legacy* se llama **service_role**. ⚠️ Esta es secreta: nunca la ponga en el código ni la envíe por WhatsApp.
3. Arriba toque el botón **Connect** → busque **Session pooler** → copie la dirección que empieza con `postgresql://postgres.`.
4. Reemplace `[YOUR-PASSWORD]` por la clave del paso 2.1. 📋 Anótela como **DB_URL**.

### Paso 3 · Cloudflare Pages (publicar la app en internet)

1. Entre a **https://dash.cloudflare.com/sign-up** y cree la cuenta con su Gmail. No pide tarjeta.
2. En el menú vaya a **Workers & Pages** → **Create** → pestaña **Pages** → **Connect to Git** (o **Import an existing Git repository**).
3. Autorice a GitHub y elija el repositorio `taller-distrilogico`.
4. En **Build settings** ponga:
   - **Framework preset:** `React (Vite)`. Si no aparece, elija `None`.
   - **Build command:** `npm run build`
   - **Build output directory:** `dist`
5. Abra **Environment variables (advanced)** y agregue:

   | Nombre | Valor |
   |---|---|
   | `VITE_SUPABASE_URL` | la Project URL del paso 2.5 |
   | `VITE_SUPABASE_ANON_KEY` | la Publishable/anon key del paso 2.5 |
   | `SUPABASE_URL` | la misma Project URL |
   | `SUPABASE_SERVICE_ROLE_KEY` | la Secret/service_role key. Toque **Encrypt** para ocultarla. |
   | `NODE_VERSION` | `22` |

6. Toque **Save and Deploy** y espere unos 2 minutos.
7. 📋 La app queda publicada en una dirección como **https://taller-distrilogico.pages.dev**. Ese es el enlace que usará todo el personal.

> Si después cambia alguna variable, vaya a **Deployments** y toque **Retry deployment** para que se aplique.

**3b. Fotos (Cloudflare R2, gratis hasta 10 GB)**
1. En Cloudflare, menú **R2 Object Storage** → **Create bucket**. Nombre: `taller-fotos`. Ubicación automática. **Create bucket**. (Si le pide activar R2, el plan gratis no cobra mientras no pase de 10 GB.)
2. Vaya a **Workers & Pages** → su proyecto → **Settings** → **Bindings** → **Add** → **R2 bucket**.
   - **Variable name:** `FOTOS`
   - **R2 bucket:** `taller-fotos`
3. Guarde y vuelva a publicar (**Deployments → Retry deployment**).

Las fotos no son públicas: solo las ven usuarios con sesión activa, y solo suben fotos el supervisor y el maestro.

### Paso 4 · Google Drive (recibir los respaldos)

1. Entre a **https://script.google.com** con su Gmail → **Nuevo proyecto**.
2. Borre lo que aparece y pegue el contenido de `herramientas/google_drive_respaldo.gs`.
3. En la línea `const CLAVE = '…'` cambie el texto por una clave larga inventada, por ejemplo `Taller-2026-respaldo-x8Kq3PzL`. 📋 Anótela como **DRIVE_TOKEN**.
4. Guarde con el disquete. Arriba elija la función **probar** y toque **Ejecutar**.
5. Google le pedirá permisos: **Revisar permisos** → su cuenta → **Configuración avanzada** → **Ir a proyecto (no seguro)** → **Permitir**. Es su propio script; es seguro.
6. Toque **Implementar** → **Nueva implementación** → el engranaje → **Aplicación web**:
   - **Ejecutar como:** Yo
   - **Quién tiene acceso:** Cualquier usuario
7. Toque **Implementar**. 📋 Copie la **URL de la aplicación web** (termina en `/exec`) y anótela como **DRIVE_URL**.

En su Drive aparecerá la carpeta **Respaldos Taller Distrilogico**.

### Paso 5 · Tareas automáticas en GitHub

1. En GitHub, abra su repositorio → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**.
2. Cree estos 5 secretos, uno por uno:

   | Name | Secret |
   |---|---|
   | `SUPABASE_URL` | Project URL |
   | `SUPABASE_ANON_KEY` | Publishable/anon key |
   | `SUPABASE_DB_URL` | la DB_URL del paso 2.5 |
   | `DRIVE_SCRIPT_URL` | la DRIVE_URL del paso 4 |
   | `DRIVE_SCRIPT_TOKEN` | la DRIVE_TOKEN del paso 4 |
   | `FLOTA_API_URL` | la dirección de la API de flota de la empresa (…/taller/api/v1/flota/unidades/) |
   | `FLOTA_API_TOKEN` | *(solo si la API pide clave)* la clave que le dé sistemas |

3. Vaya a la pestaña **Actions**. Si aparece un aviso, toque **I understand my workflows, go ahead and enable them**.
4. Pruebe el respaldo: a la izquierda elija **Respaldo semanal** → **Run workflow** → **Run workflow**.
5. En 2 o 3 minutos debe salir un ✅ verde y un archivo `.zip` nuevo en su carpeta de Drive.

### Paso 6 · Botón “Hacer respaldo SQL ahora” (opcional)

Este paso es opcional: el respaldo automático de cada domingo funciona aunque no lo haga.

1. En GitHub: su foto (arriba a la derecha) → **Settings** → **Developer settings** → **Personal access tokens** → **Fine-grained tokens** → **Generate new token**.
2. Complete:
   - **Repository access:** *Only select repositories* → `taller-distrilogico`.
   - **Permissions → Actions:** *Read and write*.
3. Genere el token y 📋 cópielo.
4. En Cloudflare Pages → su proyecto → **Settings** → **Variables and Secrets**, agregue:
   - `GITHUB_TOKEN` = el token (cifrado).
   - `GITHUB_REPO` = `su-usuario/taller-distrilogico`.
5. Vuelva a publicar con **Retry deployment**.

### Paso 7 · Primer ingreso y dar acceso al personal

1. Abra la dirección de la app (paso 3.7) e ingrese con usuario `admin` y su contraseña.
2. Abra **Maestros → Usuarios y roles → + Nuevo usuario**. Para cada persona:
   - **Usuario:** corto, sin espacios. Por ejemplo `cmora` o `jsalazar`.
   - **Nombre completo**.
   - **Rol:** Maestro, Supervisor, Bodega o Técnico.
   - **Contraseña inicial:** mínimo 8 caracteres. Entréguela en persona.
3. En la misma tabla, toque los **permisos extra** que quiera sumarle a cada persona (por ejemplo, "Bodega" al supervisor que cubre el domingo).
4. Abra **Maestros → Técnicos** y en cada técnico elija su **Usuario vinculado**. Así ve su perfil al ingresar.
5. Revise **Vehículos**, **Choferes**, **Clientes** y **Centros de costo**.
6. Abra **Maestros → Parámetros y clave**:
   - defina la **clave de aprobación de ajustes**;
   - escriba nombre, RUC, dirección y teléfono de la empresa para los PDF.
7. **Instalar en tablet o celular:** abra el enlace en Chrome → menú ⋮ → **Instalar aplicación** o **Agregar a la pantalla principal**.

**Roles y permisos:**

| Rol | Puede |
|---|---|
| Maestro | Todo: usuarios y roles, Maestros, parámetros, clave de aprobación, exportación. |
| Supervisor | Asesor de servicios / jefe de patio: OT, hallazgos, trabajos, técnicos, imprevistos, cierre y asistencia (desde la Fase 2). En la Fase 1 ve Maestros solo si tiene el permiso extra "Editar catálogos". |
| Bodega | OT abiertas, repuestos a la OT e Inventarios (desde la Fase 3). |
| Técnico | Su perfil (teléfono y contacto de emergencia). Desde la Fase 2: OT abiertas y su observación en las OT donde está asignado. Nunca ve costos. |

| Permiso extra | Para qué sirve |
|---|---|
| Bodega | Despachar repuestos y usar Inventarios. |
| Aprobar ajustes | Aprobar ajustes del kardex con la clave de aprobación. |
| Gestión de personal | Asistencia, novedades, días libres y vacaciones. |
| Ver costos | Ver tarifas, costos de repuestos, mano de obra y terceros. |
| Editar catálogos | Editar vehículos, choferes, clientes, proveedores, listas y el catálogo de trabajos (sección 7: "editables por Supervisor si se le da permiso"). |

Los conductores (choferes) **no tienen usuario**.

### Ambiente de pruebas (recomendado)

Una copia de la página con su propia base de datos, para probar cada entrega antes de pasarla a la original. Se reconoce por la **franja amarilla** arriba. Guía completa paso a paso: **`docs/AMBIENTE_PRUEBAS.md`**.

### Actualizar una base que ya está en uso

Si ya tenía instalada la versión anterior (actas y OT), **no ejecute `INSTALAR_TODO.sql`**. Haga esto una sola vez:

1. Antes, descargue un respaldo: en la app anterior, **Exportación → Descargar exportación completa**.
2. En Supabase → **SQL Editor** → **New query**, pegue `base_de_datos/007_unificada_fase1.sql` y toque **Run**.
3. Otra **New query** con `base_de_datos/008_supabase_v2.sql` → **Run**.
4. Otra **New query** con `base_de_datos/009_fase2_ot.sql` → **Run** (OT por segmentos).
   Luego otra con `base_de_datos/010_tempario_mecanica.sql` → **Run** (tempario de mecánica y eléctricos definido con los técnicos).
   Y otra con `base_de_datos/011_tempario_reubicar.sql` → **Run** (pasa dirección, refrigeración e inyección a sus cápsulas).
   Y otra con `base_de_datos/012_permisos_api.sql` → **Run** (da a los usuarios con sesión acceso a las tablas; necesario en proyectos nuevos de Supabase).
   Y otra con `base_de_datos/013_fase3a_inventario.sql` → **Run** (Inventarios: artículos, saldo inicial, movimientos e importación del kardex).
   Y otra con `base_de_datos/014_fase3b_bodega.sql` → **Run** (bodega: repuestos en la OT con salida automática en el kardex).
   Y otra con `base_de_datos/015_fase3c_kardex.sql` → **Run** (conteos, comparación mensual y cierre, compras, herramientas, pérdidas, componentes y Hunter).
   Si ya había ejecutado el 013 antes, vuelva a ejecutarlo una vez **antes** del 015 (guarda el kilometraje con 3 decimales, como el kardex) y después importe otra vez el kardex.
   Y otra con `base_de_datos/016_fase4_cierre.sql` → **Run** (terceros, control de calidad, acta de entrega, cierre y costos de la OT).
   Y otra con `base_de_datos/017_fase5_personal.sql` → **Run** (turnos, feriados, asistencia, novedades, vacaciones y días libres, saldos y utilización).
   Y otra con `base_de_datos/018_fase6_tableros.sql` → **Run** (tableros y reportes, producción e historial del técnico, contactos, fecha de compromiso de la OT).
   Y otra con `base_de_datos/019_fase7_compras.sql` → **Run** (módulo de compras y rol Compras).
   Y otra con `base_de_datos/020_fase8_actas_llantas.sql` → **Run** (actas de unidades con el rol Controlista, llantas y descuentos a choferes).
   Y otra con `base_de_datos/021_fase9.sql` → **Run** (rescates, portal de proveedores, reparaciones, factura XML, aprobación de cambios de bodega y control de saldo).
   Y otra con `base_de_datos/022_fase10_caja_chica.sql` → **Run** (caja chica dentro de Compras).
   Y otra con `base_de_datos/023_fase11.sql` → **Run** (líder de taller, bodega de soldadura, horas extras y nómina).
   Y otra con `base_de_datos/024_fase12.sql` → **Run** (gerente, ventas, flota y parados, cuadrilla, tablero del día y cartera por pagar).
   Y otra con `base_de_datos/025_fotos.sql` → **Run** (fotos para todos los usuarios internos).
   Y otra con `base_de_datos/026_fase13.sql` → **Run** (análisis de compras y ficha técnica de aceite y filtros).
   Y otra con `base_de_datos/027_friccion.sql` → **Run** (taller de fricción).
   Y otra con `base_de_datos/028_claves.sql` → **Run** (cada usuario puede cambiar su contraseña; registro de quién la cambió).
   Y otra con `base_de_datos/029_clave_proveedor.sql` → **Run** (el proveedor también cambia su contraseña desde su portal).
   Y otra con `base_de_datos/030_ventas_editar.sql` → **Run** (corrige el error al editar una cotización de venta).
   Y otra con `base_de_datos/031_ventas_finalizar.sql` → **Run** (finalizar ventas con la guía del Syscompsa y el correo de descuento).
   Y otra con `base_de_datos/032_ventas_tarifas.sql` → **Run** (mano de obra a $15 la hora sin margen encima, tarifas por tipo de cliente y reporte de ventas).
   Y otra con `base_de_datos/033_bodegas_y_mas.sql` → **Run** (bodega de controlistas, nombre comercial del proveedor, proveedor en la reparación, revisión del técnico, piezas entre unidades y salidas masivas para el S3 del Syscompsa).
   Y otra con `base_de_datos/034_factura_adjuntos.sql` → **Run** (el proveedor adjunta el PDF y el XML de su factura; compras los abre).
   Y otra con `base_de_datos/035_cartera_gestion.sql` → **Run** (cartera: solo pasa a por pagar lo que tiene OC; el resto queda en pendiente de gestión).
   Y otra con `base_de_datos/036_portal_adjudicadas.sql` → **Run** (el proveedor ve y puede facturar todo lo que se le adjudicó).
   Y otra con `base_de_datos/037_compras_mejoras.sql` → **Run** (proveedor por línea, devoluciones a proveedores, cerrar lo pendiente y líneas bloqueadas con cotizaciones).
   Y otra con `base_de_datos/038_ventas_editar_maestro.sql` → **Run** (el maestro puede editar una cotización de venta ya enviada o aceptada, con motivo).
   Y otra con `base_de_datos/039_trabajos_bloques.sql` → **Run** (los trabajos de la OT se registran por bloques de 0:30; el tempario queda de referencia).
   Y otra con `base_de_datos/040_recepcion_unificada.sql` → **Run** (hallazgos en la recepción, sin aprobación; el técnico también los anota).
   Y otra con `base_de_datos/041_sincronizar_flota.sql` → **Run** (sincronización con el sistema de flota: unidades, km, choferes y WhatsApp). Luego agregue el secreto `FLOTA_API_URL` en GitHub (paso 5).
   Y otra con `base_de_datos/042_personal_chat_y_mas.sql` → **Run** (personal de apoyo en asistencia, tope de bloques, acta flexible y chat interno).
   Y otra con `base_de_datos/043_chat_proveedores.sql` → **Run** (los proveedores pueden escribir a compras por el chat).
   Y otra con `base_de_datos/044_compras_por_tipo.sql` → **Run** (cada línea de la SC con su tipo, “Qué vende” en proveedores e invitaciones por tipo). Para probar: `prueba_044.sql` y `node pruebas/prueba_044.cjs`.
   Y otra con `base_de_datos/045_invitar_por_linea.sql` → **Run** (al invitar a cotizar se marcan con visto las líneas exactas; cada línea dice para qué unidad es y la solicitud toma el tipo de sus líneas). Para probar: `prueba_045.sql` (y `prueba_044.cjs` lo prueba en pantalla).
   Y otra con `base_de_datos/046_adjudicar_parcial.sql` → **Run** (elegir proveedor aunque falten precios: lo demás queda pendiente o se rechaza). Para probar: `prueba_046.sql`; en pantalla `preparar_046.sql` y `node pruebas/prueba_046.cjs`.
   Y otra con `base_de_datos/048_costo_km.sql` → **Run** (tablero de costo por km, solo maestro). Luego en el sistema: Costo mnto. vs km → *Cargar datos desde un HTML* con su archivo. Para probar: `CHART_JS=/ruta/chart.umd.js node pruebas/prueba_048.cjs`.
   Y otra con `base_de_datos/049_costo_km_inventario.sql` → **Run** (en el tablero, inventario = solo artículos contables del kardex; lo demás es gasto). Se prueba con la misma `prueba_048.cjs`.
   Y otra con `base_de_datos/050_medida_compras.sql` → **Run** (medida Unidades / Litros / Galones en la solicitud de compra). Para probar: `psql … -f pruebas/prueba_050.sql`.
   Y otra con `base_de_datos/051_conteo_formal_e_inhabilitar.sql` → **Run** (inhabilitar códigos y conteo con fecha de corte). Después, una sola vez, el archivo **privado** `051b_conteo_04-12-2026_PRIVADO.sql` (no se sube a GitHub) → **Run**: deja el conteo del 04/12 por aprobar en Inventarios → Conteos. Para probar: `prueba_051.sql`, y `preparar_051.sql` + `node pruebas/prueba_051.cjs`.
   Y otra con `base_de_datos/052_actas_pdf_enlace.sql` → **Run** (Enviar al chofer abre su chat de WhatsApp con un enlace privado al PDF del acta, válido 30 días). Para probar: `preparar_fase8.sql` y `node pruebas/prueba_fase8.cjs`.
   Y otra con `base_de_datos/053_actas_proximo_aceite.sql` → **Run** (en el acta, el próximo cambio de aceite de motor y de caja y corona; se ve en la ficha del vehículo). Para probar: `prueba_053.sql` y `node pruebas/prueba_fase8.cjs`.
   Y otra con `base_de_datos/054_odometro_diario.sql` → **Run** (el registro de componentes toma solo el km de cada día desde la sincronización de flota; Hunter queda de respaldo). Para probar: `prueba_054.sql`.
   Y otra con `base_de_datos/055_reglas_comunes_seguras.sql` → **Run** (arregla el error “record new has no field creado_por” al aprobar compras o al guardar el km). Se puede correr las veces que haga falta. Para probar: `prueba_055.sql`.
   Y otra con `base_de_datos/056_flota_desde_pc.sql` → **Run** (la flota se sincroniza desde una PC de la oficina, porque el servidor de flota no deja entrar a GitHub). Luego: Flota → Sistema de flota → *Generar clave para la PC*, y en esa PC abrir `pc_sincronizar_flota/INSTALAR.bat` (vea `LEAME.txt` en esa carpeta). Para probar: `prueba_056.sql`, `CLAVE=… node pruebas/prueba_056.mjs` y `node pruebas/prueba_056.cjs`.
   Y otra con `base_de_datos/057_flota_cada_10_minutos.sql` → **Run** (la flota pasa a sincronizarse cada 10 minutos sin llenar la bitácora). Para probar: `prueba_057.sql`.
   Y otra con `base_de_datos/058_flota_sincronizar_ahora.sql` → **Run** (botón **Sincronizar ahora** en Flota; buscar chofer por apellido). En la PC de la oficina: copie la carpeta nueva `pc_sincronizar_flota` y doble clic en **ACTUALIZAR.bat**. Para probar: `prueba_058.sql`, `CLAVE=… node pruebas/prueba_058.mjs` y `CLAVE=… node pruebas/prueba_058.cjs`.
   Y otra con `base_de_datos/059_alertas_actas_recetas.sql` → **Run** (fotos en las actas, alertas de actas faltantes, rol coordinador de flota, OT rentadas en violeta y recetas preventivas). Para probar: `prueba_059.sql` y `node pruebas/prueba_059.cjs`.
   Y otra con `base_de_datos/060_tipo_ot_lineas_ventas.sql` → **Run** (cambiar el tipo de la OT; líneas libres de ventas en la OT). Para probar: `prueba_060.sql` y `node pruebas/prueba_060.cjs`.
   Y otra con `base_de_datos/061_montacargas_comisiones.sql` → **Run** (módulo Montacargas con revisión 360, margen en la línea libre y Comisiones). Para probar: `prueba_061.sql` y `node pruebas/prueba_061.cjs` (usuarios `operador` y `supmc`).
   Y otra con `base_de_datos/063_tecnico_tarea_sin_iva.sql` → **Run** (en la receta preventiva, un técnico por cada tarea; proformas de ventas sin IVA). El reporte de parados en imagen y los roles en Usuarios son solo pantalla. Para probar: `prueba_063.sql` y `node pruebas/prueba_063.cjs`.
   Y otra con `base_de_datos/064_supervisor_mc_solo_asigna.sql` → **Run** (el supervisor de montacarguistas solo asigna operadores). Para probar: `prueba_064.sql` y `node pruebas/prueba_064.cjs` (usuario `supmc`).
   Y otra con `base_de_datos/065_receta_elegir_trabajo.sql` → **Run** (en la receta preventiva se elige el trabajo y el técnico de las tareas que no están enlazadas al tempario). Para probar: `prueba_065.sql`.
   Y otra con `base_de_datos/066_receta_tarea_es_trabajo.sql` → **Run** (cada tarea del plan preventivo queda como su propio trabajo: en la receta solo se elige el técnico; revise las horas estándar en Tempario → Lubricación / preventivo, vienen en 0,5 h). Para probar: `prueba_066.sql` y `node pruebas/prueba_066.cjs`.
   Y otra con `base_de_datos/067_permisos_lineas_montacargas.sql` → **Run** (permisos por usuario “Líneas libres en la OT” y “Montacargas”, rol **Jefe de montacargas** y ambiente de montacargas separado con su propio tempario). Después: Maestros → Usuarios → ponga a Damián el rol *Jefe de montacargas*; **Dar un permiso a varios** para líneas libres; y cargue el tempario en Maestros → **Catálogo montacargas**. Para probar: `prueba_067.sql` y `node pruebas/prueba_067.cjs`.
   Y otra con `base_de_datos/068_sincronizar_sin_borrado_total.sql` → **Run** (arregla “No se pudo sincronizar · DELETE requires a WHERE clause” en Flota). Para probar: `prueba_068.sql`, y en Flota toque **Sincronizar ahora**.
   Y otra con `base_de_datos/069_compra_ingreso_manual.sql` → **Run** (botón **Ya ingresó a mano en bodega** en la SC para cerrar las que bodega ingresó por Movimientos, sin duplicar el kardex). Para probar: `prueba_069.sql` (después de `preparar_fase9.sql`) y `node pruebas/prueba_069.cjs` (después de `preparar_037.sql`).
   Y otra con `base_de_datos/070_ventas_guia_repetida_correo.sql` → **Run** (la misma guía del Syscompsa en varias ventas, y al finalizar se registra el asunto o enlace del correo). Para probar: `prueba_070.sql`.
   Y otra con `base_de_datos/071_kardex_saldo_corrido.sql` → **Run** (en Inventarios → Movimientos cada fila muestra el saldo que quedó después de ese movimiento). Para probar: `prueba_071.sql`.
   Y otra con `base_de_datos/073_sid_turnos.sql` → **Run** (Solicitudes de flota que llegan de SID: inspecciones reprobadas y pedidos del coordinador). Luego configure la conexión (sección *Conexión con SID* más abajo). Para probar: `prueba_073.sql` y `node pruebas/prueba_073_api.mjs`.
   Y otra con `base_de_datos/074_flota_desde_la_nube.sql` → **Run** (la flota —unidades, km y choferes— llega por internet con la misma conexión de SID; ya no hace falta la PC de la oficina). Necesita `SID_URL` en Cloudflare (sección *Conexión con SID*). Para probar: `node pruebas/prueba_074.mjs`, y en Flota → Sistema de flota toque **Sincronizar ahora**: debe decir *Por internet (sin PC)*.
   Y otra con `base_de_datos/076_sid_cupos_whatsapp.sql` → **Run** (cupo de 25 unidades por día al programar solicitudes de SID, turno nocturno y mensaje de WhatsApp al chofer). Para el turno nocturno, el maestro pone su cupo en Parámetros → `cupo_turnos_noche`. Para probar: `prueba_076.sql`.
   Y otra con `base_de_datos/090_tablero_turnos.sql` → **Run** (después del 089: tablero gráfico de turnos de SID; cuenta los turnos que se pasan a otro día). Para probar: `preparar_090.sql` y `node pruebas/prueba_090.cjs`.
   Y otra con `base_de_datos/091_actas_sid_bitacora_ot.sql` → **Run** (después del 090: pedidos de SID para actas, orden de la inspección visual, solicitudes del chofer informativas y bitácora diaria de la cuadrilla). Para probar: `preparar_091.sql` y `node pruebas/prueba_091.cjs`.
   Y otra con `base_de_datos/092_terceros_informativos.sql` → **Run** (después del 091: los trabajos de terceros ya no impiden cerrar la OT; la factura se puede poner después). Para probar: `pruebas/prueba_cierre.sql`.
   Y otra con `base_de_datos/093_cotizacion_rentados.sql` → **Run** (después del 092: la OT de un carro rentado no se cierra sin su cotización de Ventas ligada). Para probar: `pruebas/prueba_093.sql`; y `preparar_093.sql` + `node pruebas/prueba_093.cjs`.
   Y otra con `base_de_datos/094_tempario_montacargas.sql` → **Run** (después del 093: carga el tempario de montacargas 3 t del asesor, con tiempo propio para Hangcha 4x4). Para probar: `pruebas/prueba_094.sql`.
   Y otra con `base_de_datos/095_sid_solo_turnos.sql` → **Run** (después del 094: de SID solo entran los turnos del coordinador, no las inspecciones visuales reprobadas). Para probar: `pruebas/prueba_095.sql`.
   Y otra con `base_de_datos/096_sid_actas_pedidas.sql` → **Run** (después del 095: los turnos de SID con motivo «acta» van solo al módulo de Actas). Para probar: `pruebas/prueba_096.sql`.
   Y otra con `base_de_datos/097_reabrir_ot.sql` → **Run** (después del 096: el maestro puede reabrir una OT cerrada escribiendo una observación). Para probar: `pruebas/prueba_097.sql`.
   Y otra con `base_de_datos/098_inventario_rapido.sql` → **Run** (después del 097: Inventarios y el resto del sistema cargan más rápido; no cambia datos). Para probar: `pruebas/prueba_098.sql`.
   Y otra con `base_de_datos/099_mcp_asistentes.sql` → **Run** (después del 098: vista para el conector de asistentes de IA; ver sección 3n-c). Para probar: `pruebas/prueba_099.sql`.
   Y otra con `base_de_datos/100_ot_parados_revision.sql` → **Run** (después del 099: OT de unidades paradas en rojo, revisión de 20 puntos del mecánico en vez del control de calidad de mecánica, marca de la llanta al despacharla, día por trabajo, OT de reparación para stock sin carro con ingreso a bodega). Para probar: `pruebas/prueba_100.sql` y, con Vite + simulador, `node pruebas/prueba_100.cjs`.
   Y otra con `base_de_datos/101_bodega_soldadura_kardex.sql` → **Run** (después del 100: la bodega de soldadura pasa a tener su propio kardex con códigos propios; lo que tenía pasa como saldo inicial; rol **Bodeguero de soldadura** que no ve bodega matriz; compras para la bodega de soldadura; en la OT, Repuestos con dos espacios). Después: Maestros → Usuarios → crear el usuario del bodeguero de soldadura con ese rol. Para probar: `pruebas/prueba_101.sql` y, con Vite + simulador, `node pruebas/prueba_101.cjs` (usuario de prueba `bodsold`).
   Y otra con `base_de_datos/102_personitas_tecnicos.sql` → **Run** (después del 101: menú **Estado de técnicos** con personitas y foto; producción por técnico con semáforo verde/amarillo/rojo; asistencia, saldos y utilización con personitas; buscar técnicos, personas, OT y proveedor escribiendo). No cambia datos. Para probar: `pruebas/prueba_102.sql` y `node pruebas/prueba_102.cjs`.
   Y otra con `base_de_datos/106_menos_escrituras.sql` → **Run** (después del 105: la sincronización automática de flota ya no reescribe las unidades y choferes que no cambiaron; alertas de actas cada 15 min; regla de la cuadrilla del servidor cada 10 min. Debe decir *Listo 106*).
   Y otra con `base_de_datos/109_produccion_trabajos_carros.sql` → **Run** (solo lee: trabajos y carros atendidos por técnico para la imagen de WhatsApp de Producción. Debe decir *Listo 109*).
   Y otra con `base_de_datos/110_produccion_imagen.sql` → **Run** (solo lee: datos de las 2 imágenes de producción, Mecánica y Soldadura, con el motivo de las ausencias. Debe decir *Listo 110*).
   **121:** ejecute `base_de_datos/121_vendedor_por_cotizacion.sql` y suba el zip; solo quien tiene rol o permiso Ventas (no maestro ni gerente) cobra comisión de vendedor (121b: se corrigió para el permiso extra; volver a ejecutar el 121) y el vendedor se cambia en cada cotización. Prueba: `pruebas/prueba_121.sql` y `pruebas/prueba_121.cjs` (antes `preparar_121.sql`).
   **138 (nómina: Recalcular sobre la nómina abierta):** no tiene SQL; solo suba el zip.

   **137 (solo el personal del taller en la nómina):** ejecute `base_de_datos/137_personal_en_nomina.sql` (dice *Listo 137*) y luego el script privado de la lista del taller que se le envió aparte (no está en el repositorio); suba el zip, Ctrl+Shift+R y Nómina → *Recalcular*. Prueba: `psql … -f pruebas/prueba_137.sql`.

   **136 (nómina operativa y administrativa + reporte para RRHH):** ejecute `base_de_datos/136_nomina_operativa_administrativa.sql` (dice *Listo 136*), suba el zip y presione Ctrl+Shift+R. Luego: Nómina → *Esquema de pago* → ponga el sueldo de cada administrativo; Maestros → Parámetros → `correo_rrhh` (correo de RRHH); Nómina → *Recalcular* el período. Prueba: `psql … -f pruebas/prueba_136.sql` y `node pruebas/prueba_136.cjs`.

   **135 (nómina solo de técnicos):** no tiene SQL; solo suba el zip.

   **134 (fotos: aviso claro de Google Drive):** no tiene SQL; solo suba el zip. Si una foto no se guarda, el aviso ahora dice entre paréntesis qué respondió Google; vea qué hacer en `docs/fotos_google_drive/GUIA.md` → *Si algo falla*.

   **133 (supervisor de reemplazo, h:mm, unidades y cambiar trabajo):** ejecute `base_de_datos/133_reemplazo_horas_unidades.sql` (después del 132; debe decir *Listo 133*), luego el script privado `133b_PRIVADO_supervisor_reemplazo_diciembre.sql` que se le entregó aparte (no está en GitHub: marca a los supervisores titulares y los días de diciembre del técnico que los reemplazó; al final muestra una tabla con lo marcado y lo que falte) y suba el zip. Pruebas: `pruebas/prueba_133.sql` (base limpia) y `pruebas/prueba_133.cjs` (después de la anterior, con Vite y el simulador).

   **132 (cierre de bodega de soldadura):** ejecute `base_de_datos/132_cierre_bodega_soldadura.sql` (después del 131; debe decir *Listo 132*) y suba el zip. Prueba: `pruebas/prueba_132.sql` (antes `prueba_101.sql`).
   **131 (cierres en montacargas y líder de soldadura):** ejecute `base_de_datos/131_cierres_montacargas_soldadura.sql` (después del 129; debe decir *Listo 131*) y suba el zip. En Usuarios dé el permiso *Cerrar mecánica en OT de montacargas* a quien gestiona montacargas y *Ver OT de montacargas* al líder de soldadura. Prueba: `pruebas/prueba_131.sql` (antes `preparar_fase9.sql`).
   **129 (recorrido de Hunter automático en costo por km):** ejecute `base_de_datos/129_recorrido_automatico_costo_km.sql` (después del 128; debe decir *Listo 129*) y suba el zip. Abra Costo mnto. vs km: arriba dice cuántos días de Hunter agregó. Pruebas: `pruebas/prueba_129.sql` y `pruebas/prueba_129.cjs` (antes `preparar_fase13.sql`).
   **128 (tres cierres de OT, OT de cuadrilla, documento por artículo e ingresos):** ejecute `base_de_datos/128_cierres_cuadrilla_ingresos.sql` (después del 127; debe decir *Listo 128*) y suba el zip. Luego, en Maestros → Usuarios, dé a Eddy Rodríguez el permiso *Abrir OT de cuadrilla*. Desde ese momento las OT piden los cierres de mecánica (jefe de patio), soldadura (si hay trabajos de soldadura) y bodega (si hay repuestos) antes de cerrarse. Pruebas: `pruebas/prueba_128.sql` (después de `preparar_fase9.sql`) y `pruebas/prueba_128.cjs` (antes `preparar_fase9.sql` + `preparar_128.sql`).
   **127 (REVISAR RASTREO):** ejecute `base_de_datos/127_revisar_rastreo.sql` (después del 126; debe decir *Listo 127*) y suba el zip. Se llena con la próxima lectura de Hunter (o toque «Actualizar ahora» en Inventarios → Registro de componentes → Flota y km). Pruebas: `pruebas/prueba_127.sql` y `pruebas/prueba_127b.cjs` (antes `preparar_127.sql`).
   **126 (ver un carro en vivo en Hunter):** ejecute `base_de_datos/126_hunter_link_en_vivo.sql` (después del 125; debe decir *Listo 126*) y suba el zip. Usa las mismas variables `HUNTER_USUARIO` y `HUNTER_CLAVE` del 125. Para probar: Flota y parados → toque un carro → «Ver en vivo (Hunter)». Pruebas: `pruebas/prueba_126.mjs` (Hunter simulado) y `pruebas/prueba_126b.cjs` (pantalla).
   **125 (km de Hunter automático):** (1) ejecute `base_de_datos/125_hunter_automatico.sql` (debe decir *Listo 125*; se puede repetir). (2) En Cloudflare Pages → el proyecto → Settings → Variables and Secrets → agregue, tipo **Secret**, `HUNTER_USUARIO` y `HUNTER_CLAVE` (usuario y contraseña de XService que dio Hunter; no se mandan por chat). (3) Suba el zip (Cloudflare vuelve a publicar y toma las variables). No hay que tocar GitHub: la tarea «Conexion con SID» de cada 5 minutos también lee Hunter una vez por hora. Para ver que funciona: Inventarios → Registro de componentes → Flota y km → «Actualizar ahora» y a los 5 minutos el recuadro debe decir «funcionando». Pruebas: `pruebas/prueba_125.sql`, `pruebas/prueba_125_hunter.mjs` (Hunter simulado) y `pruebas/prueba_125b.cjs` (pantalla; antes `prueba_125.sql`).
   **124:** ejecute `base_de_datos/124_flota_en_conector.sql` (solo cambia una vista; se puede repetir) y suba el zip. El conector de asistentes (MCP) ya trae el estado de flota de SID, el turno de hoy, el chofer y la hora del cambio. Prueba: `pruebas/prueba_mcp.mjs` (con la base recién reiniciada).
   **123 (espacio de Supabase):** fuera de horario. (1) Respaldo opcional con `RESPALDO_bitacora_123_PRIVADO.sql` (no va a GitHub). (2) Ejecute `base_de_datos/123_bitacora_compacta.sql`. (3) Ejecute `select compactar_bitacora();` y presione Run hasta que diga «Quedan 0» (cada Run trabaja unos 20 segundos y se detiene solo; pueden ser 20 a 40 Run). (4) Ejecute SOLO `vacuum full bitacora_auditoria;` (el sistema puede ir lento 1-3 minutos). (5) Revise el tamaño con `select pg_size_pretty(pg_database_size(current_database()));`. Prueba: `pruebas/prueba_123.sql`.
   **122:** ejecute `base_de_datos/122_bateria_serie_al_despachar.sql` y suba el zip; en la OT la serie de la batería nueva se escribe al despachar y la del casco es opcional (la foto del casco también). Prueba: `pruebas/prueba_122.sql` (después de `preparar_fase13.sql`).
   **120:** ejecute `base_de_datos/120_reingresos.sql` y suba el zip; Tableros → Reingresos y franja REINGRESO en la OT. Prueba: `pruebas/prueba_120.sql` y `pruebas/prueba_120.cjs` (antes `preparar_120.sql`).
   **117 a 119 en una sola entrega:** se entregan juntos como `117_baterias_completo.sql` (los tres scripts seguidos, se puede repetir sin daño) y un solo zip. Si ya ejecutó alguno por separado, igual puede correr el completo.
   **119:** ejecute `base_de_datos/119_baterias_dos_por_carro.sql` (después del 118) y suba el zip; posición de cada batería, «Cambia las 2» en la OT y vista «Por carro». Prueba: `prueba_119.sql` y `node pruebas/prueba_119.cjs` (con `preparar_fase13.sql` y `preparar_117.sql`).
   **118:** ejecute `base_de_datos/118_baterias_revision_fotos.sql` (después del 117) y suba el zip; el supervisor marca si la serie de cada foto de batería coincide. Prueba: `prueba_118.sql` y `node pruebas/prueba_118.cjs` (con `preparar_fase13.sql`, `preparar_117.sql` y `preparar_118.sql`).
   **117:** ejecute `base_de_datos/117_baterias_por_serie.sql` y suba el zip; aparece Inventarios → Baterías y el despacho de baterías en la OT pide la serie y el casco. Prueba: `psql … -f pruebas/prueba_117.sql` (con `preparar_fase13.sql`) y `node pruebas/prueba_117.cjs` (con `preparar_fase13.sql` y `preparar_117.sql`).
   **116:** ejecute `base_de_datos/116_plan_compra_unidades.sql` y suba el zip; el plan de compra pasa los litros de la ficha a galones o tanques. Prueba: `node pruebas/prueba_116.cjs` (con `preparar_112.sql`).
   **115:** ejecute `base_de_datos/115_km_hunter_desde_costo_km.sql` y suba el zip; al abrir el tablero de costo por km los km de Hunter pasan solos al Registro de componentes. Prueba: `node pruebas/prueba_115.cjs`.
   **114:** ejecute `base_de_datos/114_estados_inhabilitado_baja_vendido.sql` y suba el zip. Prueba: `reiniciar_bd.sh`, `preparar_fase13.sql` y `node pruebas/prueba_114.cjs`.
   **113 (sin SQL):** suba el zip: en Inventarios → Registro de componentes las unidades paradas salen en rojo. Para probar: `reiniciar_bd.sh`, `psql … -f pruebas/preparar_fase13.sql` y `node pruebas/prueba_113.cjs`.
   Y otra con `base_de_datos/112_inventario_visual_plan_compra.sql` → **Run** (Inventarios → Saldo actual con vista **Visual**: tanques, filtros, baterías y motores de arranque; Compras → **Plan de compra del mes**. Debe decir *Listo 112*). Para probar: `reiniciar_bd.sh`, `psql … -f pruebas/preparar_fase13.sql`, `psql … -f pruebas/preparar_112.sql` y, con Vite + simulador, `node pruebas/prueba_112.cjs`.
   Y otra con `base_de_datos/111_importar_innova.sql` → **Run** (pantalla Maestros → **Importar OT del Innova**: sube el Excel de trabajos del Innova y pasa las OT cerradas con sus trabajos y técnicos. Debe decir *Listo 111*). Para probar: `reiniciar_bd.sh` y, con Vite + simulador, `node pruebas/prueba_111.cjs`.
   **107 (sin SQL):** suba el zip; trae `.github/workflows/sid-turnos.yml` con el **vigilante**: cada 5 minutos revisa que la base responda y, si no, la tarea *Conexion con SID* queda en rojo con el aviso *LA BASE DE DATOS NO RESPONDE* y GitHub le manda un correo. Para recibirlo: en GitHub, su foto (arriba a la derecha) → **Settings** → **Notifications** → **Actions** → marque **Email** y **Only notify for failed workflows**.
   Y otra con `base_de_datos/105_conteos_rapidos.sql` → **Run** (después del 104: Conteos de bodega sin bajar todo el kardex — lista de conteos con sus totales ya sumados. Debe decir *Listo 105*. Prueba: `reiniciar_bd.sh`, `psql … -f pruebas/preparar_105.sql` y `node pruebas/prueba_105.cjs`).
   Y otra con `base_de_datos/104_rendimiento.sql` → **Run** (después del 103: sistema más rápido — la regla de seguridad de las OT ya no se calcula fila por fila, las reglas nuevas se calculan una vez por consulta e índices para OT, actas, conteos, compras y rescates; no cambia lo que cada usuario ve. Debe decir *Listo 104*. Para medir con volumen en la base de pruebas: `psql … -f pruebas/volumen_rendimiento.sql`).
   Y otra con `base_de_datos/103_rrhh_choferes_nuevos.sql` → **Run** (después del 102: rol **Recursos humanos** con el menú **Choferes nuevos** —proceso, agenda, registro en Excel y unidades separadas— y consulta de actas; el acta de entrega asigna al chofer nuevo y la de recepción deja la unidad sin chofer; la sincronización de flota ya no deshace el acta; permiso **Ver revisiones 360 de montacargas**). Después: Maestros → Usuarios → crear el usuario de RRHH con rol *Recursos humanos* y dar el permiso *Ver revisiones 360 de montacargas* a los técnicos de montacargas. Para probar: `psql … -f pruebas/prueba_103.sql` y `node pruebas/prueba_103.cjs` (con Vite y el simulador; usuario de prueba `rrhh`).
   Y otra con `base_de_datos/089_actas_ot_rescate_solumar.sql` → **Run** (controlistas corrigen actas con observación; en la OT el tiempo va en *veces de 0:10*; acta de entrega opcional y control de calidad solo para suspensión, frenos y embrague; botón de WhatsApp al cerrar; OT de tipo **Rescate** en naranja; rol **Administrativo Solumar** que revisa las inspecciones 360 de montacargas). Después: Maestros → Usuarios → crear los usuarios de Solumar con ese rol. Para probar: `preparar_089.sql` y `node pruebas/prueba_089.cjs` (usuario de prueba `solumar`).
   Y otra con `base_de_datos/086_rol_analista.sql` → **Run** (rol **Analista de información**: solo ve el tablero de costo por km, sin cambiarlo, y descarga el *Reporte OC y S3*). Después: Maestros → Usuarios → crear el usuario con ese rol. Para probar: `CHART_JS=/ruta/chart.umd.js node pruebas/prueba_086.cjs` (usuario de prueba `analista`).
   Y otra con `base_de_datos/085_km_componentes.sql` → **Run** (Inventarios → Registro de componentes usa solo el km del sistema de flota del día de cada cambio; al final dice cuántas unidades tienen lecturas de km y la fecha de la última). Para probar: `preparar_085.sql` y `node pruebas/prueba_085.cjs`.
   Y otra con `base_de_datos/084_compras_uso_frecuente.sql` → **Run** (después del 083: Compras → Análisis muestra solo los artículos de uso frecuente; los que salieron una sola vez se ven con *Ver también los ocasionales*). El maestro cambia cuántos meses cuentan en Parámetros → `compras_meses_frecuente`. Para probar: `preparar_fase13.sql` y `node pruebas/prueba_084.cjs`.
   Y otra con `base_de_datos/083_compras_mantenimientos.sql` → **Run** (después del 080 y el 082: Compras → Análisis muestra arriba **cuánto comprar para los cambios programados**, con días a elegir y botón *Pedir lo que falta*). Para probar: `preparar_fase13.sql` y `node pruebas/prueba_083.cjs`.
   Y otra con `base_de_datos/082_marcas_modelos_fichas.sql` → **Run** (después del 081 privado: marca y modelo de cada unidad con una sola forma de escribir, y la ficha técnica de cada modelo armada con el kardex). Al final dice cuántas unidades, cuántos modelos con ficha y cuántos carros con algo distinto. Para probar: Flota → Fichas técnicas → *Por marca y modelo*.
   **081 (vista «Por carro» en Fichas técnicas) no tiene SQL:** suba el zip. Las fichas se cargan con el archivo privado `081_fichas_desde_kardex_PRIVADO.sql` (no va a GitHub). Para probar: `node pruebas/prueba_081.cjs`.
   Y otra con `base_de_datos/080_cuadrilla_excluir_unidades.sql` → **Run** (después del 079: saca del tablero de la cuadrilla las 30 unidades que no son de la empresa; al final dice cuántas quedaron fuera). Para probar: `prueba_080.sql` y `node pruebas/prueba_079.cjs`.
   Y otra con `base_de_datos/079_cuadrilla_tablero.sql` → **Run** (tablero de camiones de colores en Flota → Cuadrilla, y la regla: revisada y sin chofer en 4 días → entra sola a parados). Suba también `functions/api/sid.js` (viene en el zip). Los días se cambian en Parámetros → `cuadrilla_dias_sin_chofer`. Para probar: `prueba_079.sql` y `node pruebas/prueba_079.cjs`.
   **078 (fotos en la revisión 360 de montacargas) no tiene SQL:** suba los archivos del zip. Para probar: `node pruebas/prueba_061.cjs`.
   **077 (OT con pestañas, como el Innova) no tiene SQL:** solo suba los archivos del zip y espere que Cloudflare publique. Para probar: `node pruebas/prueba_077.cjs`.
   Y otra con `base_de_datos/075_flota_cada_5_minutos.sql` → **Run** (la flota y las solicitudes de SID se actualizan cada 5 minutos). Suba también `.github/workflows/sid-turnos.yml` (viene en el zip).
   Si ya había corrido 059 o 060 antes, corra también `base_de_datos/060b_permisos_lectura.sql` → **Run** (da permiso de lectura a las tablas nuevas; arregla "permission denied for table planes_mantenimiento" al cargar la receta).
   Y otra con `base_de_datos/047_avisos.sql` → **Run** (campanita de avisos). Para que suene el celular siga `docs/AVISOS_CELULAR.md`. Para probar: `prueba_047.sql`, luego `node pruebas/prueba_047.cjs` y `node pruebas/prueba_avisos_push.mjs`.
5. Configure las fotos (paso 3b) y vuelva a publicar la app en Cloudflare (**Deployments → Retry deployment**) si no se publicó sola.

Qué cambia en sus datos (no se borra nada):
- Roles: **administrador → Maestro**, **jefe de taller → Supervisor**, **técnico → Técnico**. Los usuarios **gerencia** y **consulta** pasan a Supervisor pero **quedan inactivos**: actívelos en Maestros → Usuarios si corresponde.
- Vehículos "inactivo" o "baja" pasan a **parado**.
- Los técnicos reciben un código (T01, T02…). Cámbielo en Maestros → Técnicos si usan otro.
- Los sistemas anteriores se convierten en cápsulas de mecánica. Carrocería, Plataforma, Lavado, Otros y Embrague quedan inactivos (los datos que los usan se conservan).
- Las OT del sistema anterior quedan guardadas tal cual (formato "anterior"). Las nuevas usan los segmentos. Las actas de entrega y recepción vuelven en la Fase 4 (acta de entrega de la OT).

## 3. Probar la Fase 1

Requiere los datos de ejemplo (`900_datos_ejemplo.sql`) o sus datos reales. Siga este guion en PC y en celular:

1. **Ingreso y roles**
   - Ingrese con una contraseña equivocada: dice "Usuario o contraseña incorrectos".
   - Ingrese como **maestro**. El menú lateral muestra todos los módulos; los de fases futuras dicen "FASE N".
2. **Catálogo de soldadura** (Maestros → Catálogo soldadura)
   - Debe ver 8 cápsulas: las 6 de la maqueta con sus elementos e intervenciones, y Portallantas y Escalerillas vacías. Tanque de lixiviados dice "Sin complejidad".
   - Toque **Editar** en Compuertas. Toque **+ Intervención**, escriba "Cambiar bisagra completa", 1,8 horas, y guarde.
   - Toque **Catálogo** (botón gris del recuadro azul). En la ventana "Gestión de catálogo extensible", agregue a PORTALLANTAS el elemento "Portallantas trasero" con la intervención "Fabricar portallantas", 4 horas.
   - Toque **Exportar**: se descarga el Excel. Puede editarlo y volver a cargarlo con **Importar Excel** (agrega y actualiza, nunca borra).
3. **Catálogo de mecánica:** 12 cápsulas con el aviso "Sin intervenciones — agregar en Maestros".
4. **Técnicos y tarifas**
   - En Técnicos, cree uno nuevo (código S03).
   - En **Tarifas**, registre su tarifa por hora con la fecha desde la que rige.
5. **Vehículos:** abra DP1034 (rentada a cliente). Al elegir "Rentado a cliente" pide el cliente y el centro de costo queda solo en MNTOPL3RAS.
6. **Intervalos preventivos:** los 8 sistemas del kardex con sus valores (aceite 10.000 km cabezal / 6.000 km plataforma, etc.).
7. **Listas:** revise las del taller y las del kardex (motivo de cambio de llanta, kit de embrague, etc.).
8. **Parámetros y clave:** defina la clave de aprobación. Queda "DEFINIDA" y no se puede ver.
9. **Permisos extra:** en Usuarios, dé "Editar catálogos" al supervisor. Ingrese como supervisor:
   - ve Maestros, pero no Usuarios, Tarifas ni Parámetros;
   - Técnicos es de solo lectura;
   - Choferes sí lo puede editar.
10. **Bodega:** ve Inventarios (Fase 3) y no Maestros, ni escribiendo la dirección.
11. **Técnico (en celular):** entra directo a su **Perfil**. Puede cambiar su teléfono y su contacto de emergencia; los demás campos tienen 🔒. No ve Maestros ni los ambientes.

En el entorno de pruebas los usuarios son `admin` (maestro), `jefe` (supervisor), `bodega` y `tecnico`, todos con la contraseña `prueba123`.

---

## 3b. Probar la Fase 2

Ingrese como **supervisor** (`jefe`) y siga este guion:

1. **Abrir la OT:** Órdenes de trabajo → **Nueva OT**.
   - Tipo **Golpe / siniestro**. Escriba `dp176` y elija el vehículo: aparece su ficha (tipo, marca, centro de costo, propio/rentado, edad).
   - Escriba km 100: no deja seguir porque es menor al último. Corrija a **98500**, combustible **F**, **Marcar todo OK**.
   - Solicitud del chofer: “La compuerta trasera no cierra” (Soldadura) y “Frenos largos” (Mecánica).
   - **Abrir orden de trabajo**: sale la OT con sus segmentos. En el segmento 1 toque **Agregar foto**.
2. **Ambiente Soldadura** (botón rojo de la OT):
   - Cápsula **Compuertas** → **Inspeccionar** → **Bisagras** → **Resoldar** → complejidad **Grave**, cantidad 2, técnicos **S01** y **S02**, causa Golpe → **+ AGREGAR TRABAJO**. Producción: 0,5 × 2 × 1,4 = **1,40 h**, 0,70 h a cada uno.
   - Cápsula **Tanque de lixiviados** (sin complejidad) → Válvulas → Reparación de válvula → marque **Ver todos**, técnicos **S01** y **M01**, **Cambiar reparto** 70/30, origen **Hallazgo** “Válvula con fuga”.
   - En **Cabina** toque ✓ (**Inspeccionado OK**).
   - **NOVEDADES** → Imprevisto → guarde, y apruébelo con ✓.
3. **Ambiente Mecánica:** las cápsulas sin catálogo dicen “Sin intervenciones — agregar en Maestros”.
4. **Ver OT:**
   - Segmento 2: la línea 1 quedó **Atendida**; marque la 2 como **No realizada** con su motivo.
   - Segmento 3: el hallazgo y el % de hallazgos.
   - Segmento 5: cambie el trabajo 1 a **Terminado**, agregue fotos de antes/después y la observación del supervisor.
   - Pruebe pasar la OT a **Entregado / cerrado** con trabajos pendientes: no lo permite.
5. **Técnico (en celular):** ingrese como `tecnico` (M01) → **Trabajos asignados** → **Ver OT y observar** → escriba su observación. Queda con su código, fecha y hora, y no la puede editar. No ve cómo cambiar estados.

---

## 3c. Probar la entrega 3a (Inventarios)

Necesita el archivo `inventario_datos.json` más reciente del kardex (OneDrive).

1. Ingrese como **maestro** → **Inventarios** → pestaña **Importar kardex** → **Elegir archivo** → **Importar ahora**.
   - Tarda menos de un minuto. Al final sale el **Reporte de verificación de saldos**: debe decir **“Todos los saldos coinciden”**.
   - **Descargar Excel** baja el saldo de cada artículo antes (kardex) y después (sistema).
   - Se puede volver a importar un archivo más nuevo: lo que ya existe se actualiza, lo nuevo se agrega y lo eliminado en el kardex queda anulado.
2. **Resumen:** artículos, valor del inventario contable, negativos, bajo mínimo, sin movimiento 60+ días y movimientos por mes.
3. **Saldo inicial 1-ago:** el conteo oficial, bloqueado, con sus resúmenes por criterio y nota.
4. **Saldo actual:** busque un artículo y haga clic: se abre su ficha con el kardex (saldo inicial + cada movimiento con su saldo).
   **Exportar Excel** baja las hojas SALDO INICIAL 1-AGO, MOVIMIENTOS y SALDO ACTUAL con las mismas columnas del kardex.
5. **Movimientos:**
   - **Ingreso rápido:** escriba como en Excel (código, salida, móvil…). La fila se guarda sola al pasar a otra fila. Una salida sin OT pide el motivo en Observaciones. Si el artículo no existe, toque **＋ Crear** (queda como extracontable).
   - **Entrada / Salida con formulario.** Clic en una fila del historial para editarla o **Anular** con motivo.
   - Filtros por fechas, texto, móvil, OT, quién registró, contables/extracontables, entradas/salidas, salidas contables sin S3 y ajustes.
6. Ingrese como **bodega**: ve Inventarios sin la pestaña Importar, y sin costos si no tiene el permiso **Ver costos**.

Las pestañas marcadas **3c** (componentes, conteos, comparación mensual, compras, herramientas, pérdidas, listas y ajustes) se construyen en la entrega 3c; sus datos ya quedan guardados al importar.

---

## 3d. Probar la entrega 3b (Bodega y repuestos en la OT)

Use una OT **de prueba**: mientras bodega siga anotando en el kardex anterior, lo que se despache aquí se duplicaría al importar el archivo final.

1. Como **supervisor**, abra una OT de prueba y registre un trabajo en **Mecánica** (por ejemplo, Embrague y caja → Cambio de kit de embrague, técnico M01).
2. Ingrese como **bodega** (o maestro) → **Bodega · OT abiertas**: cada OT es una tarjeta con su número, móvil, tipo, días abierta y repuestos. Las que están en estado *Esperando repuestos* se resaltan.
3. Toque la tarjeta → **Despachar repuesto**:
   - Busque el artículo por código o nombre (muestra saldo y si es contable o extracontable).
   - Cantidad, **técnico que retira** (primero salen los asignados a la OT) y **trabajo al que va**. Si no corresponde a un trabajo, deje “No corresponde…” y elija el **taller**.
   - Si el trabajo es de un sistema preventivo (kit de embrague, frenos, aceite, inyección, llantas), los campos de componente se llenan solos; se pueden cambiar.
   - Si la salida deja el saldo en negativo, lo avisa (se permite, como en el kardex).
4. En la lista: ✏️ **Corregir** (cambia la misma salida del kardex) o **Anular línea** con motivo; ↺ **Devolución a bodega** (entrada enlazada a la OT).
5. **Inventarios → Movimientos**, filtro OT: la salida aparece sola con la OT, el móvil, el km y sin S3. Ahí solo se completa el **S3 / E2 / factura**; la cantidad se corrige desde la OT.
6. Como **maestro**, en la OT (segmento 6) se ve el costo de cada línea y los totales de **repuestos de mecánica** y **de soldadura**. Los extracontables dicen “sin costo (extracontable)”. El técnico ve los repuestos sin costos.

---

## 3e. Probar la entrega 3c (resto del kardex)

Antes: en **Maestros → Parámetros y clave** defina la clave de aprobación, y en **Maestros → Usuarios** dé el permiso **Aprobar ajustes** a quien apruebe.

1. **Resumen:** los cinco grupos del kardex (inventario, despachos con su gráfico por día y repeticiones, insumos, componentes y gestión de bodega). Botones **Reporte de gestión de inventario** y **Reporte de componentes** (Excel o PDF, por mes, año o rango).
2. **Conteos:** aparecen los conteos del kardex. **Nuevo conteo** (por ejemplo, “Artículos con saldo negativo”) → se cuenta **a ciegas** (no se ve el saldo) → **Terminar y enviar a aprobación** → **Aprobar y ajustar saldos** con la clave. Los ajustes aparecen en Movimientos.
3. **Comparación mensual:** elija el mes → **Cargar kardex del sistema** (el archivo del sistema contable) o **Pegar saldos del sistema** → escriba el conteo físico (Enter = siguiente fila) → **Ajustar kardex al físico** (clave) → **Cerrar mes** (clave). Con el mes cerrado no se registran movimientos ni despachos con esa fecha; **Reabrir mes** también pide la clave. **Exportar cuadre** baja el Excel.
   - Al cargar el kardex del sistema con costos, los repuestos de las OT de ese mes se recalculan con el costo nuevo; con el mes cerrado quedan fijos.
4. **Compras / Herramientas / Pérdida de insumos:** ingreso rápido tipo Excel, formulario, anular con motivo. En una compra, **Registrar entrada a bodega** la marca recibida y registra la entrada.
5. **Registro de componentes:** matriz y pronóstico por sistema (vencidos, próximos, bajo uso), clic en un móvil para su ficha, historial, **Por confirmar** (✓ es cambio / ✕ relleno), plan semanal, flota y km de Hunter (**Adjuntar reporte de Hunter** o **Pegar**) y parámetros (los cambia el maestro).
6. **Listas y ajustes:** listas desplegables, estado de la clave y **Descargar el kardex completo (Excel)** con todas las hojas.

---

## 3f. Probar la Fase 4 (terceros, calidad, acta y cierre)

Antes: en **Maestros → Proveedores** marque como “taller externo” (o “ambos”) a los talleres a los que se envían trabajos; en **Maestros → Tarifas** ponga la tarifa por hora de los técnicos (para la mano de obra).

1. Abra una OT de prueba con un trabajo terminado.
2. **Segmento 7 · Trabajos de terceros → Enviar trabajo a tercero:** descripción y trabajo de la OT (o taller). Agregue **2 cotizaciones**: el cuadro las ordena y marca la **más barata**.
   - **Aprobar:** el supervisor aprueba hasta **2 por semana** y hasta **$300**; pasado eso, solo el maestro (parámetros `limite_terceros_semana` y `limite_aprobacion_jefe` en Maestros → Parámetros).
   - **Seguimiento:** OC, fecha de salida (→ *En taller externo*), retorno (→ *Retornado*), factura y valor (→ *Facturado*) y garantía. Si la factura supera lo aprobado más que la tolerancia (10 %), avisa.
3. **Control de calidad → Hacer control** (un usuario distinto de los técnicos de la OT): checklist de Maestros → Listas. Para aprobar todo debe estar OK. **Rechazar** devuelve el trabajo a *En proceso*.
4. **Acta de entrega → Registrar acta:** km de salida (no menor al de ingreso), combustible, chofer que recibe, checklist comparado con el ingreso y **firmas** de quien recibe y de quien entrega. Botón **PDF del acta**.
5. **Cierre de la OT y costos:** la lista de condiciones se pone en verde; **Cerrar OT**. Se ve el tiempo en cada estado e **Imprimir OT (PDF)**. Con **Ver costos**: repuestos, terceros y mano de obra interna por mecánica y soldadura, y el total.

## 3g. Probar la Fase 5 (gestión de personal)

Antes (una sola vez):
- **Maestros → Turnos:** ya vienen *Lunes a viernes* 09:00–18:00, *Nocturno* 20:00–05:00, *Sábado · grupo mañana* 09:00–13:00, *Sábado · grupo mediodía* 12:00–18:00 y *Domingo* 09:00–15:00. Corrija las horas de los sábados si no son esas (toque el turno).
- **Maestros → Técnicos:** a cada técnico póngale su **turno base** (diurno o nocturno), los **días de vacaciones pendientes** a una fecha de arranque y los **días libres a favor** que se le deban.
- **Maestros → Feriados:** registre los feriados del año.

1. **Gestión de personal → Asistencia del día:** aparecen todos con su turno y “P” (presente). Marque solo lo distinto (F falta, A atraso con las horas de descuento, Pe permiso, etc.) y **Guardar asistencia**. Las vacaciones y licencias aprobadas ya vienen marcadas. Sábado y domingo empiezan en “—” (no le toca): use el botón del grupo que vino.
   - Si el día es feriado, a quien trabajó se le suma **1 día libre** a favor.
2. **Vacaciones y permisos:** el técnico pide desde su celular (**Calendario y licencias → Solicitar**). Usted ve las pendientes, revisa el calendario y **aprueba o rechaza**. También puede **registrar** una ausencia ya aprobada (por ejemplo, una licencia médica).
3. **Calendario:** el mes con quién falta cada día. Se pone en rojo si faltan más de 2 técnicos del mismo taller (parámetro `max_ausentes_por_taller`).
4. **Novedades:** capacitación, calamidad, llamado de atención… (tipos en Maestros → Listas). También se ven los imprevistos aprobados de las OT.
5. **Saldos:** vacaciones (saldo de arranque + 15 días por año − tomadas) y días libres (feriados trabajados − tomados).
6. **Horas y utilización:** diario, semanal o período 24 a 23: horas estándar de los trabajos ÷ horas presentes de la asistencia.

## 3h. Probar la Fase 6 (tableros, portal del técnico y contactos)

Antes (una sola vez):
- **Maestros → Centros de costo:** marque “Entra al costo por km” en los centros cuyas unidades se miden por km.
- **Maestros → Catálogo de soldadura → elemento:** ponga el **costo de la pieza nueva** de los elementos que se suelen reparar (para “Fabricar o comprar”).
- Para ver dólares en los tableros, el usuario necesita el permiso **Ver costos** (el maestro lo tiene siempre).

1. **Técnico (en el celular):** *Producción estándar* (diaria, semanal, período 24 a 23 o mes, con gráfico y los últimos 5 períodos), *Historial de trabajos* y *Contactos del taller* (teléfono, WhatsApp y quién está disponible hoy). Todo con botones Excel y PDF.
2. **En la OT:** arriba a la derecha, **Compromiso** = fecha prometida de entrega. Si no se pone, se espera la entrega en 3 días (parámetro `dias_objetivo_ot`).
3. **Tableros y reportes** (supervisor y maestro), cada pestaña con período, Excel y PDF:
   - **Taller:** OT abiertas y atrasadas, horas de vehículo parado, cumplimiento de fecha, % de hallazgos, no realizados y retrabajos (misma unidad y mismo trabajo antes de 90 días).
   - **Producción por técnico:** horas estándar, imprevistos, horas presentes y utilización de todos; toque un nombre para ver su producción o su historial.
   - **Mecánica:** costo por km por unidad (gasto de mecánica ÷ km de Hunter) y preventivos vencidos y próximos (del registro de componentes).
   - **Soldadura:** gasto por causa, por zona y por edad de la plataforma, plataformas problema y **fabricar o comprar** (si reparar costó más del 55 % de la pieza nueva en 12 meses).
   - **Bodega:** los indicadores del kardex (el supervisor los ve sin poder cambiar nada).
   - **Clientes:** por cliente, OT, insumos, trabajos y terceros de sus unidades rentadas, para la conciliación y el cobro.

## 3i. Probar la Fase 7 (compras)

Antes (una sola vez):
- **Maestros → Usuarios:** cree el usuario de la persona de compras con el rol **Compras** (o sume el permiso extra “Compras” a alguien).
- **Maestros → Proveedores:** registre los proveedores a los que se cotiza.
- El límite está en **Maestros → Parámetros → `limite_aprobacion_compras`** (500).

1. **Pedir:** desde la OT (segmento 6 → **Pedir compra**; puede pasar la OT a “Esperando repuestos”), desde bodega (botón **Agregar bajo mínimo**) o en **Compras → Nueva solicitud**. Cada línea es un artículo del kardex o una descripción libre (servicio, herramienta, EPP…).
2. **Cotizar (compras):** **Agregar cotización** por proveedor con el precio de cada línea. El cuadro comparativo marca la **más barata**; botón **Cuadro comparativo** para el PDF.
3. **Elegir:** hasta **$500** queda aprobada por compras. Por encima pasa a **Por aprobar** y la aprueba (o devuelve) **solo el maestro**.
4. **OC:** se emite en **Alpwin** y aquí se registra su número; la entrega estimada sale del plazo de la cotización.
5. **Recepción (bodega o compras):** total o parcial, con factura/guía y E2. Los artículos del kardex **entran solos a bodega** (no se tipean de nuevo). Si se anula la recepción, se anulan esas entradas.
6. **Factura (compras):** número y valor; avisa si supera lo aprobado más la tolerancia (10 %).
7. **Indicadores:** abiertas, por aprobar, con unidad parada, entregas atrasadas, gasto y días de entrega por proveedor, ahorro frente a la cotización más cara. Excel y PDF.

## 3j. Probar la Fase 8 (actas de unidades y llantas)

Antes (una sola vez):
- **Maestros → Usuarios:** cree al controlista con el rol **Controlista** (o sume el permiso extra “Actas de unidades”). El supervisor también puede hacer actas.
- **Maestros → Checklist de accesorios:** ponga el **valor de reposición** de cada accesorio (es lo que se descuenta al chofer si se pierde).
- **Maestros → Vehículos:** revise que cada unidad tenga su **configuración de ejes** (de ahí salen las posiciones de las llantas).

1. **Entregar unidad** (controlista, en el celular): unidad y chofer, km, combustible, motivo (reingreso, contratación…) → accesorios → **llantas** (toque cada llanta: estado, labrado, marca y serie) → daños → firmas del chofer y de la empresa. La unidad queda asignada al chofer.
2. **Recibir unidad:** igual, pero cada paso se compara con la última entrega: accesorios que estaban OK y faltan, llantas que empeoraron o cambiaron de serie y daños nuevos. Antes de firmar se ve el resumen de **novedades del chofer**.
   - Los accesorios perdidos quedan en **Descuentos a choferes** con su valor.
   - Los daños y las llantas pasan como **hallazgos a la OT** de la unidad (se abre una si no hay). El supervisor ve el aviso en su Inicio.
3. **Actas → Por unidad / Por chofer:** historial, llantas actuales, daños vigentes y novedades de cada chofer.
4. **Actas → Descuentos a choferes:** el supervisor o el maestro marca lo que ya se descontó en el rol o lo justifica; Excel y PDF para nómina.
5. **En la OT → Llantas:** estado de cada posición al ingreso y las novedades del trabajo con su acción (cambio, reparación, rotación, calibración), ligadas al despacho de bodega de la llanta.
6. Cada acta tiene su **PDF** con accesorios, llantas, daños, novedades y firmas.

## 3k. Probar la Fase 9 (rescates, proveedores y ajustes)

1. **Bodega:**
   - No se puede despachar más de lo que hay en saldo (ni a la OT ni a un rescate).
   - Corregir o anular un repuesto ya despachado queda **por aprobar**; lo aprueba el maestro en la OT o en Bodega. Para que otra persona apruebe, súmele el permiso extra **“Aprobar cambios de bodega”**.
   - Las devoluciones siguen directas.
   - El espacio de la **foto del repuesto retirado** ya está; se activa con las fotos (parámetro `exigir_foto_repuesto_retirado`).
2. **Compras:**
   - Tipo nuevo **“Servicio de reparación”**: se registra el envío al proveedor y, al recibirlo reparado, entra al kardex.
   - El bloque de OC se quitó: la **OC de Alpwin** se escribe en **Factura**, donde también se carga el **XML** del SRI (llena número, fecha, valor, RUC y clave de acceso). Se puede recibir sin OC.
3. **Rescates en ruta** (menú *Rescates en ruta*):
   - El supervisor crea el rescate y asigna técnicos.
   - El técnico, en **Mis rescates**, escribe la bitácora.
   - Bodega despacha repuestos y, al volver, **liquida** lo usado y lo devuelto (lo no usado vuelve al kardex).
   - El supervisor cierra con las horas reales; si requiere taller, se abre la OT con la bitácora.
   - Lo usado es costo de la unidad (sale en el costo por km).
4. **Portal de proveedores:**
   - Cree el usuario con el rol **Proveedor** y elija a qué proveedor representa.
   - En la compra o en el trabajo de tercero de la OT: **Invitar proveedores**. El proveedor cotiza desde su portal y su proforma entra al cuadro comparativo.
   - El proveedor también puede enviar proformas por su cuenta (Compras → *Proformas de proveedores* → Vincular), informar el avance y subir su factura (XML) para que compras la acepte.
   - El proveedor **no ve nada más** del sistema.
5. **Compras → Pendiente por facturar** (maestro y compras): lo adjudicado sin factura al cierre del mes, por proveedor, terminado o en proceso, y lo facturado en el mes.

## 3l. Probar la Fase 10 (caja chica)

Está en **Compras → Caja chica** (la usan compras y el maestro).

1. **Fondo de $300** y **tope de $40 por gasto**. El maestro los cambia en *Fondo y tope*.
2. **Registrar gasto:**
   - Elija la categoría (Repuestos menores, Insumos, **Rescates**, Movilización, Alimentación, Trámites, Otros; se editan en *Maestros → Listas*), el detalle y el comprobante. Si es factura electrónica, cargue el **XML** y se llenan el número, los valores y el proveedor.
   - Puede indicar la **unidad, la OT o el rescate**: el gasto suma al costo de esa unidad.
   - Si es **repuesto o insumo**, marque *Entra a bodega* y elija el artículo: **entra al kardex** y después bodega lo despacha a la OT o al rescate como siempre.
   - Si pasa de **$40**, queda **por aprobar del maestro**.
3. **Vales:** *Entregar vale* da efectivo a un técnico o chofer. Cuando vuelve, registre sus comprobantes con **+ Comprobante** y luego **Rendir** con el vuelto: tiene que cuadrar con lo entregado.
4. **Reposición:** *Pedir reposición* junta los gastos justificados. El maestro la **aprueba**; cuando llega el dinero, compras pulsa **Registrar dinero recibido** con el número del comprobante y la caja vuelve a $300. La liquidación sale en **PDF** o **Excel** para contabilidad.
5. Nada se borra: un gasto o un vale se **anula** con motivo (si el gasto entró a bodega, su entrada al kardex también se anula).


## 3m. Probar la Fase 11 (líder de taller, bodega de soldadura y nómina)

1. **Mecánica y Soldadura** tienen dos pestañas: **Trabajos** (las cápsulas para elegir) y **Novedades e indicadores** (novedades, indicadores y el resumen de trabajos).
2. **Horas en formato reloj:** 1,33 h ahora se ve **1:20**. En Excel las horas siguen como número para poder sumarlas.
3. **Líder de taller** (Usuarios → rol *Líder de taller* y elegir el taller):
   - Trabaja solo en el ambiente de su taller: registra trabajos, asigna técnicos, registra imprevistos (los aprueba el supervisor), inspecciones y control de calidad.
   - No abre ni cierra OT, no maneja terceros, rescates, compras ni costos.
   - Para crear usuarios con este rol hay que volver a subir `functions/api/usuarios.js` a GitHub (entrando primero a la carpeta `functions/api`).
4. **Bodega de soldadura** (menú *Bodega de soldadura*):
   - Bodega principal pulsa **Transferir desde bodega principal**: sale del kardex y entra a la bodega de soldadura.
   - El líder de soldadura (o el supervisor) registra **lo usado**: para una OT (suma al costo de la OT) o como uso general del taller.
   - Lo que sobra se **devuelve** y vuelve al kardex.
5. **Horas extras** (Gestión de personal → *Horas extras*):
   - El sistema **sugiere** a quien salió después de su turno según la asistencia.
   - El supervisor las registra al **50 %**; solo el maestro puede poner 100 %.
   - El maestro las **valida**; solo las validadas entran a la nómina.
6. **Nómina del taller** (menú, solo el maestro):
   - En *Esquema de pago por técnico* ponga la base y los bonos de piso 0, 1 y 2 de cada técnico.
   - En *Nómina del período* elija las fechas (24 al 23) y pulse **Calcular nómina**. El piso sale del indicador de tiempo estándar (desde 100 %, 120 % y 150 %; se cambian en Maestros → Parámetros).
   - Puede marcar un piso a mano o poner un ajuste, siempre con motivo.
   - Muestra el **costo de la hora hombre** y el **valor referencial** de los trabajos hechos en casa.
   - **Excel para RRHH** con las hojas *Variables* y *HE*. Al terminar, **Cerrar nómina**.
7. **Observaciones de técnicos:** si el usuario del técnico no está vinculado a su ficha, ahora aparece el aviso. Se vincula en **Maestros → Técnicos → Usuario vinculado**.
8. **Imprimir la OT:** cada segmento sale en su propio recuadro numerado, con espacio para firmas.
9. **Carga con plantilla de Excel** (Maestros → Técnicos, Choferes, Proveedores, Clientes y **Vehículos**):
   - **Descargar plantilla** baja un Excel con las columnas y una hoja de instrucciones.
   - Llénelo y pulse **Cargar plantilla**. El sistema muestra qué es nuevo, qué se actualiza y qué tiene error, y guarda solo cuando usted confirma.
   - **Plantilla con los datos actuales** baja el Excel ya lleno con lo guardado: corrija lo que necesite y vuelva a cargarlo (sirve para arreglar muchos carros a la vez).
   - Un registro que ya existe (mismo código o cédula del técnico, cédula del chofer, RUC o nombre del proveedor o cliente) se actualiza, no se duplica.
10. **Usuarios con plantilla** (Maestros → Usuarios y roles → *Descargar plantilla* / *Cargar plantilla*): crea varios usuarios a la vez con su rol y contraseña inicial; para técnicos, con el código de su ficha quedan vinculados. Los que ya existen no se tocan.
11. **Identidad de Distrilógico:** logo en el ingreso, el encabezado, los PDF y las impresiones; ícono propio de la aplicación.
12. **Turnos de día y de noche:** cada turno muestra ☀ DÍA (diurno y sábados) o 🌙 NOCHE (nocturno y domingos) en Maestros → Turnos, en la asistencia y en la ficha del técnico.

## 3n. Probar la Fase 12 (ventas, flota, cuadrilla y cartera)

Para crear usuarios con los roles nuevos (Gerente y Ventas) hay que volver a subir `functions/api/usuarios.js`.

1. **Gerente de mantenimiento** (rol nuevo): ve y opera todo como el maestro, aprueba descuentos de ventas y planes de pago; no cambia Maestros, usuarios ni parámetros, ni ve la nómina.
2. **Ventas** (menú *Ventas*, rol nuevo *Ventas*):
   - **Nueva cotización:** cliente (se puede crear ahí mismo), unidad de la flota o del cliente, y líneas: repuestos del kardex, trabajos del catálogo o líneas libres.
   - **Precio = costo ÷ (1 − margen de la línea).** Los márgenes por línea (repuestos, llantas, lubricantes, filtros, insumos, mano de obra…) están en *Líneas y márgenes*; los cambia el maestro.
   - El descuento no puede bajar del **margen mínimo** (el sistema muestra el máximo). Con descuento, al enviar queda **por aprobar** del maestro o el gerente.
   - Ventas no ve costos. Cuando el cliente acepta, se imprime el **Formato para facturación**, facturación emite en Alpwin y se registra el número.
3. **Flota y parados** (menú *Flota y parados*):
   - **Unidades** con su estado y la **ficha** de cada vehículo (datos, tonelaje, bines, chofer, OT, paradas, revisiones, actas, costo de 12 meses). Tonelaje y bines se ponen en Maestros → Vehículos.
   - **Tabla de parados:** días, atraso frente a los días estándar del tipo de daño y lucro cesante se calculan solos; el pronóstico, responsable, repuestos y la revisión del jefe se editan; cada cambio queda en el seguimiento. Excel con el formato de siempre.
   - **Cuadrilla:** *Por atacar* (unidades sin chofer y no paradas) → el supervisor arma el recorrido → el controlista revisa en sitio (accesorios, llantas, daños) → **Lista** = Disponible para asignación; **No apta** = entra a parados. Al hacer el acta de entrega a un chofer, la unidad pasa a activa.
4. **Atención del día** (menú): se arma solo con las OT del día (programa, ingreso, unidad, trabajos, técnicos, estado), los **llamados** a taller y los parados con sus repuestos. Se actualiza cada minuto; *Pantalla completa* para el televisor. El supervisor cambia la locación, el programa y la prioridad ahí mismo.
5. **Cartera por pagar** (maestro y gerente):
   - Las facturas de compras y de terceros de OT entran solas (con su XML). También se puede cargar una factura manual con XML.
   - La **retención** sale del tipo de proveedor (Maestros → Proveedores: tipo de contribuyente, bienes o servicios, días de crédito y criticidad A/B/C). **Valide los porcentajes con contabilidad** en *Retenciones*.
   - **Programar pago** → plan de la semana → el maestro o gerente lo **aprueba** → cuando el otro departamento paga, se registra la referencia. *Calendario* con colores por criticidad.
   - El proveedor ve en su portal el estado de sus facturas.

## 3n-b. Conexión con SID (solicitudes de flota, 073)

SID es el sistema de flota de la empresa. Cuando un chofer reprueba la inspección visual, o el coordinador manda una unidad a mantenimiento, SID crea un **turno**. El taller lo recibe en **Flota → Solicitudes de SID**, lo programa o lo rechaza, y abre la OT cuando llega el carro. Cada cambio de la OT se le avisa solo a SID.

1. Corra `base_de_datos/073_sid_turnos.sql` en Supabase (SQL Editor → Run).
2. En **Cloudflare Pages → su proyecto → Settings → Variables and secrets** agregue (en *Production*):
   - `SID_URL` = la dirección del servidor de SID, solo el dominio con `https://` (la que le pasó el programador de flota, sin `/taller/api/...`).
   - `SID_API_KEY` (tipo **Secret**) = la clave de la API de integración que le dé el programador. Si todavía no hay clave, déjela sin poner.
   - `SID_CRON_CLAVE` (tipo **Secret**) = un texto largo inventado por usted (ej. 30 letras y números al azar).
   Luego **Deployments → Retry deployment** para que las tome.
3. En **GitHub → Settings → Secrets and variables → Actions → New repository secret** agregue:
   - `SITIO_URL` = la dirección de su app (ej. `https://taller-xxx.pages.dev`).
   - `SID_CRON_CLAVE` = el mismo texto del paso 2.
   La tarea **Conexion con SID** corre sola cada 5 minutos (también con Actions → Conexion con SID → Run workflow).
4. Entre como maestro → **Flota y parados → Solicitudes de SID → Conectar SID**. Desde ese momento entran las solicitudes creadas desde hoy (las anteriores no).
5. Probar: toque **Traer ahora**. Debe decir *Conectado* y la hora de la última consulta. Si sale un error, se ve en el mismo recuadro (por ejemplo, si falta `SID_URL` o no se volvió a publicar en Cloudflare).
6. Con el script 074, la misma conexión trae la flota (unidades, km y choferes) cada 5 minutos (script 075): en Flota → Unidades → *Sistema de flota de la empresa* debe salir **Por internet (sin PC)**. Desde ahí la PC de la oficina ya no hace falta.

Nunca pegue `SID_API_KEY` ni `SID_CRON_CLAVE` en el chat ni en capturas: van solo en Cloudflare y GitHub.

## 3n-c. Conector para asistentes de IA (ChatGPT, MCP, 099)

Permite que un asistente consulte el SOT **solo lectura** con el usuario de cada persona. Detalle completo: `docs/MCP_ASISTENTES.md`.

1. Supabase → SQL Editor → correr `base_de_datos/099_mcp_asistentes.sql` (después del 098).
2. Cloudflare → Workers & Pages → el proyecto → **Settings → Variables and secrets** → **Add** → nombre `MCP_CLAVE`, tipo **Secret**, valor: un texto largo inventado (40 o más letras y números al azar). No lo pegue en ningún chat.
3. Subir el zip y esperar la publicación (si la variable se creó después, **Deployments → Retry deployment**).
4. Probar: abrir `https://sistemaoperacionaltaller.pages.dev/.well-known/oauth-authorization-server` → debe empezar con `{"issuer":`. Si muestra la app, recargue con Ctrl + F5 (la app guardada en el navegador puede tapar la dirección).
5. En ChatGPT: **Agregar servidor MCP personalizado** → URL `https://sistemaoperacionaltaller.pages.dev/mcp`, Autenticación **OAuth** → Crear → entrar con el usuario del SOT (el mismo de la app, sin @ también sirve).
6. Prueba local (programador): `sh pruebas/reiniciar_bd.sh`, correr el 099, `node pruebas/prueba_mcp.mjs` (44 comprobaciones; con `URL_MCP=http://localhost:8788` prueba contra `wrangler pages dev`).

## 3o. Manuales

- **Menú → Manual:** cada usuario ve fichas cortas de su rol (para qué sirve, flujo en dibujo, pasos y consejos) y las puede imprimir o guardar en PDF.
- El maestro puede ver el manual de cualquier rol y el **Manual maestro** (toda la lógica del sistema), que también está en `docs/MANUAL_MAESTRO.md`.
- Para cambiar el manual de usuarios: `src/lib/manual.ts`. Para el manual maestro: `docs/MANUAL_MAESTRO.md` (se muestra solo en la app).

## 3p. Fotos (Google Drive)

Ejecute `base_de_datos/025_fotos.sql` y siga **`docs/fotos_google_drive/GUIA.md`** (programa de Google en el Gmail del taller + dos variables en Cloudflare). Hay fotos en la recepción de la OT, antes y después de los trabajos, repuesto retirado, llantas, compras y reparaciones, actas, parados, rescates, ficha de la unidad, cuadrilla y caja chica.

## 3q. Probar la Fase 13 (cuánto comprar y ficha técnica)

1. **Flota y parados → Fichas técnicas:** elija un modelo “Sin ficha” → **Llenar** → litros de aceite de motor (con su artículo del kardex) y filtro de aceite → **Guardar ficha**. Todos los carros de ese modelo la heredan.
2. Abra uno de esos carros (Flota → toque el código): se ve la **Ficha técnica de mantenimiento**. Pruebe **Distinto en este carro** con otra cantidad.
3. Para llenar muchos modelos: **Descargar plantilla** → llene en Excel → **Cargar plantilla**.
4. **Compras → Análisis: cuánto comprar:** arriba, **Cuánto comprar para los cambios programados** (elija 15–90 días; *Pedir lo que falta*). La tabla arranca en **Pedir ahora**. Toque **¿Cómo se calcula?**, marque artículos y **Pedir lo sugerido**: se arma la solicitud sola.
5. Los parámetros (meses de promedio, días de cobertura, seguridad, días de entrega por defecto y horizonte de mantenimientos) están en Maestros → Parámetros (`compras_…`).


## 3r. Probar el taller de fricción

1. **Maestros → Técnicos:** al técnico de fricción póngale especialidad **Fricción (sueldo fijo)**. Su usuario debe estar vinculado a esa ficha.
2. **Taller de fricción → Trabajos y precios:** revise los trabajos y ponga el precio de la pieza nueva y el artículo del kardex de la pieza reconstruida.
3. En una OT abra el segmento **FR → Mandar pieza a fricción** (o en el taller: **Recibir pieza** para stock).
4. Bodega toca la pieza y **despacha** los insumos. El técnico de fricción entra con su usuario: **Iniciar** → **Terminada**.
5. Bodega toca **Entregar** (a la OT o a bodega). Vea **Indicadores**.

---

## 4. Uso diario

- **Todo se configura en Maestros**, sin tocar el programa. Nada se borra: se desactiva (desmarque "Activo" o cambie el estado).
- **Tempario de mecánica:** ya viene cargado desde `referencias/tempario_mecanica_electricos.xlsx` (160 trabajos). Dirección (cajetín y barras), Refrigeración (radiador, bomba de agua, intercooler) e Inyección y combustible (inyectores, bomba de inyección, cañerías) quedaron en sus cápsulas. Los tiempos en días se pasaron a horas-hombre con jornada de 8 h (1 persona 2 días = 16 h). Cada trabajo se puede corregir en Maestros → Catálogo mecánica (nombre, horas, grupo, código, nota, mover de cápsula).
- **Catálogo de trabajos:** cada componente es una cápsula. Las intervenciones son del componente y sirven para todos sus elementos. El tiempo estándar son **horas-hombre totales**: si el trabajo exige dos personas, póngalo ya multiplicado.
- **Vehículos:** al cambiar el estado (activo, parado, venta, trámite) ponga la fecha del cambio. El historial de paradas queda guardado.
- **Bitácora:** Maestros → Exportación y bitácora muestra quién cambió qué y cuándo.
- **Cada unidad que entra:** el asesor abre la OT con la solicitud del chofer. En los ambientes, el supervisor registra lo que se hace en cada cápsula (o marca “Inspeccionado OK”). Lo que se encuentra en la revisión entra como **hallazgo**.
- **Varios técnicos en un trabajo:** el tiempo estándar son horas-hombre totales y se reparte en partes iguales; si no fue así, toque **Cambiar reparto** (ej. 70/30).
- **El técnico no marca terminado:** lo escribe en su observación y el supervisor cambia el estado del trabajo.
- **Cerrar la OT:** sin trabajos pendientes o en proceso. Lo del chofer y los hallazgos son informativos (091); los terceros también (092: la OC, fechas y factura se llenan en Seguimiento cuando se tengan, aunque la OT ya esté cerrada). Control de calidad solo con suspensión, frenos o embrague; acta de entrega opcional (089). Si el carro es **rentado**, además debe tener ligada su cotización de Ventas (093).

---

## 5. Respaldos y cómo restaurar

**Qué respaldos existen:**
1. **Automático, cada domingo:** un ZIP en Google Drive, en la carpeta *Respaldos Taller Distrilogico*. Se guardan los últimos 12. Además queda una copia 30 días en GitHub (Actions → la ejecución → *Artifacts*). Contiene:
   - `base_completa.sql`: el respaldo SQL completo.
   - `usuarios_inicio_sesion.sql`.
   - `csv/` con una tabla por archivo.
   - `diccionario_datos.csv`.
2. **Manual, cuando quiera:** en la app, **Exportación** → **Descargar exportación completa** (CSV, Excel, diccionario e índice de archivos). Con el paso 6 hecho, también el botón **Hacer respaldo SQL ahora**.

### Restaurar en un proyecto nuevo de Supabase

1. Cree un proyecto nuevo (paso 2.1).
2. **No** ejecute `INSTALAR_TODO.sql`.
3. Descomprima el último respaldo.
4. En el **SQL Editor**, pegue y ejecute en este orden:
   1. `usuarios_inicio_sesion.sql` (usuarios y contraseñas). Si da error, cree los usuarios a mano; vea la nota de abajo.
   2. `base_completa.sql` (todas las tablas, reglas y datos).
   3. `base_de_datos/005_supabase.sql` (conexión con el inicio de sesión y la carpeta de firmas).
5. Las **firmas** (imágenes PNG) están en Supabase → **Storage** → `archivos`. Para llevarlas a otro proyecto, descargue la carpeta y súbala igual en el nuevo. El archivo `indice_archivos.csv` dice qué firma corresponde a cada acta.
6. Cambie `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`, `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` en Cloudflare y vuelva a publicar.

> **Nota:** si los usuarios se crean a mano, la tabla `usuarios` debe tener el mismo `id` que el usuario de inicio de sesión. Cree cada usuario y luego corrija el id con SQL: `update usuarios set id = '<id nuevo>' where correo = '<correo>';`

### Restaurar en cualquier PostgreSQL (sin Supabase)

```bash
createdb taller
psql -d taller -f pruebas/simular_supabase.sql   # crea los roles authenticated/anon que usan los permisos
psql -d taller -f base_completa.sql
```

---

## 6. Migrar a otro servidor o sistema

El sistema se diseñó para no quedar atado a ningún proveedor:

- **PostgreSQL estándar:**
  - La lógica de negocio está en SQL estándar (archivo `003_funciones.sql`): numeración, estados, cierre de OT, validaciones y bitácora.
  - Todo lo propio de Supabase está aislado en **un solo archivo**: `005_supabase.sql` (inicio de sesión y carpeta de firmas).
- **Identificadores:** todas las tablas usan UUID, más los números legibles AR-, OT- y AE-.
- **Usuario que opera:** la función `usuario_actual()` lee el usuario de la variable `request.jwt.claim.sub`. En otro servidor basta con ejecutar `set request.jwt.claim.sub = '<uuid>'` al abrir cada conexión.
- **Archivos:** las rutas son estándar y predecibles: `año/mes/placa/AE-2026-00001/firma_conductor.png`.
- **Datos para un ERP o software de flotas:** use los CSV de la exportación junto con `DICCIONARIO_DATOS.md`.
- **App:** usa la librería de Supabase solo para leer y escribir tablas, llamar funciones y subir archivos. En otro servidor se reemplaza por PostgREST, que es la misma tecnología de código abierto que usa Supabase, o por una API propia.

---

## 7. Pasar todo a otra persona o cuenta

Las cuentas están a su nombre. Si en el futuro otra persona debe administrar el sistema:

- **GitHub:** repositorio → Settings → *Transfer ownership*. También puede agregarla como colaboradora.
- **Supabase:** Organization → *Team* → invitar como **Owner**. Después usted puede salir.
- **Cloudflare:** *Manage account* → *Members* → invitar como Administrator.
- **Google Drive:** compartir la carpeta *Respaldos Taller Distrilogico*. Para cambiar quién recibe los respaldos, la nueva persona repite el paso 4 y se actualizan los secretos del paso 5.

---

## 8. Límites del plan gratis

| Servicio | Límite gratis | Uso esperado (500 OT/mes) |
|---|---|---|
| Supabase · base de datos | 500 MB | ≈ 5 MB/mes → más de 5 años |
| Supabase · archivos (firmas) | 1 GB | ≈ 20 MB/mes → varios años |
| Cloudflare R2 (fotos) | 10 GB | ≈ 150 MB/mes (fotos de 200 KB) → más de 5 años |
| Supabase · usuarios | 50.000 usuarios activos/mes | 15 |
| Cloudflare Pages | Sin límite de visitas; 500 publicaciones/mes | Pocas |
| GitHub Actions (repositorio privado) | 2.000 min/mes | La tarea de SID cada 5 minutos usa más que eso; en repositorio **público** no hay límite. Revise en GitHub → Settings → Billing si se acercan al tope |
| Google Drive | 15 GB (compartidos con Gmail) | ≈ 10–30 MB por respaldo, se guardan 12 |

- **Supabase pausa los proyectos gratis tras 7 días sin uso.** La tarea *Mantener activa la base* lo evita consultando la base cada día. Si alguna vez se pausara, entre a supabase.com y toque **Restore project**.
- Si algún día se superara un límite, se activa el plan de pago de ese servicio y **no hay que cambiar nada** del sistema.
- **Supabase gratis usa el servidor más pequeño (Nano)** y tiene un presupuesto diario de disco. Si aparece el aviso *Disk IO Budget* o el estado *Unhealthy*, el sistema se pone lento para todos. Las entregas 104 a 107 bajaron mucho el consumo; si igual se repite, la solución es el plan **Pro** (servidor Micro con el doble de memoria y respaldos diarios).

---

## 9. Solución de problemas

| Mensaje o situación | Qué hacer |
|---|---|
| “Falta configurar la conexión con Supabase” | Faltan `VITE_SUPABASE_URL` o `VITE_SUPABASE_ANON_KEY` en Cloudflare. Agréguelas y toque **Retry deployment**. |
| “Su usuario existe pero no tiene ficha activa” | El maestro debe activarlo en **Maestros → Usuarios y roles**. Si es el primer maestro, ejecute el SQL del paso 2.4. |
| Crear usuario dice “El servidor no respondió” | Revise `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` en Cloudflare y vuelva a publicar. |
| “La base de datos no está actualizada” | Ejecute en Supabase el último archivo SQL de la versión que se publicó. |
| Arriba dice “N por enviar” | Hay actas guardadas en ese equipo. Con señal se envían solas. Si una muestra un error en rojo en **Por enviar**, léalo; por ejemplo, el vehículo ya tenía una OT abierta. |
| “El vehículo ya tiene la orden … abierta” | Cierre esa OT (trabajos terminados o no realizados y solicitud del chofer resuelta) o anúlela con motivo. |
| “No se pudo subir la foto” / “Falta conectar el almacenamiento de fotos” | Haga el paso 3b (bucket R2 con el nombre de variable `FOTOS`) y vuelva a publicar. |
| No llega el respaldo a Drive | GitHub → Actions → *Respaldo semanal*: abra la ejecución en rojo y revise que los 5 secretos estén bien escritos. |

---

## 10. Notas técnicas (para quien mantenga el sistema)

- **App:**
  - React 18 + Vite + TypeScript, PWA con `vite-plugin-pwa`.
  - Estilo: Tailwind CSS con la paleta "industrial" de las maquetas (`tailwind.config.js`), letra Inter e íconos Font Awesome instalados en la app (funcionan sin internet).
  - Sin conexión: los catálogos y los borradores se guardan en IndexedDB (`idb-keyval`).
  - Las actas se envían por una cola idempotente (`src/lib/cola.ts`): cada acta tiene `id_local`, así que reenviar no duplica.
  - PDF: `jspdf` + `jspdf-autotable`. Firmas: `signature_pad`. Excel: `xlsx`. ZIP: `jszip`.
- **Base de datos:**
  - Para cambios futuros, agregue archivos nuevos numerados (`007_…sql`) y vuelva a generar `INSTALAR_TODO.sql`.
  - El diccionario se genera solo desde la vista `v_diccionario_datos` (comentarios de cada tabla y columna).
- **Probar en una computadora:**
  ```bash
  npm install
  cp .env.ejemplo .env.local   # complete con los datos de Supabase
  npm run dev                  # abre http://localhost:5173
  ```
- **Pruebas automáticas** (`pruebas/`):
  - `prueba_flujo.sql`: reglas de la base por rol.
  - `prueba_maestros.sql`: permisos de Maestros por rol, tarifas ocultas al técnico, clave de aprobación, unidades rentadas, catálogo y preventivos.
  - `prueba_ot.sql`: OT por segmentos, cálculo de horas y reparto, hallazgos, novedades, observaciones y cierre, por rol.
  - `prueba_fase2.cjs`: abrir OT, foto, cápsulas, reparto 70/30, inspeccionado OK, imprevisto, segmentos y técnico en celular.
  - `prueba_fase3a.cjs` (con `KARDEX_JSON=ruta`): importar el kardex desde la pantalla, verificación de saldos, ingreso rápido, formulario, anulación y permisos de bodega.
  - `prueba_importar_kardex.mjs <ruta_json> [veces]`: importa el kardex en la base local sin navegador y muestra la verificación.
  - `prueba_bodega.sql`: despacho a la OT por rol, salida automática en el kardex, corrección, devolución, anulación, costos y OT cerrada.
  - `prueba_fase3b.cjs` (después de importar el kardex y `preparar_fase3b.sql`): tablero de bodega, despacho con autollenado de componente, corrección, devolución, anulación, S3 y costos en la OT.
  - `prueba_kardex3c.sql`: conteo a ciegas y aprobación con clave, carga del sistema contable, costos dudosos, ajuste al físico, recálculo de costos de la OT, cierre y reapertura de mes, compras y Hunter.
  - `prueba_fase3c.cjs` (después de importar el kardex y `preparar_fase3c.sql`): resumen, conteos, comparación mensual y cierre, compras, herramientas, componentes, Hunter y reportes.
  - `prueba_cierre.sql`: terceros (cotizaciones, límite semanal y por monto, seguimiento), control de calidad con reproceso, acta, cierre y costos por rol.
  - `prueba_fase4.cjs` (después de `preparar_fase4.sql`): terceros, control de calidad, acta con firmas, cierre y costos en el navegador.
  - `prueba_fase1.cjs`: ingreso, menú por rol, catálogo en cápsulas, técnicos, vehículos, clave, permisos extra y perfil del técnico, en Chrome de PC y de celular (deja capturas).
  - Corren contra PostgreSQL local + PostgREST + `servidor_simulado.mjs`, que imita a Supabase.
- **Fases siguientes** (sección 10 de la especificación):
  - Fase 2: OT por segmentos, ambientes Mecánica y Soldadura (cápsulas) y observaciones de técnicos.
  - Fase 3: Inventarios (kardex importado), pantalla de bodega y costos en la OT.
  - Fase 4: terceros con cotizaciones, control de calidad, acta de entrega y cierre de OT.
  - Fase 5: gestión de personal.
  - Fase 6: tableros, reportes, portal del técnico y directorio de contactos.
