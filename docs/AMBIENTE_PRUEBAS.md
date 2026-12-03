# Ambiente de pruebas · guía paso a paso

Una **copia de la página** con su **propia base de datos**, para probar cada cambio antes de pasarlo a la página que usa el taller.
Todo es **gratis**. Se configura **una sola vez** (unos 30 minutos).

| | Página original | Página de pruebas |
|---|---|---|
| Dirección | `https://taller-distrilogico.pages.dev` | `https://pruebas.taller-distrilogico.pages.dev` |
| Rama de GitHub | `main` | `pruebas` |
| Base de datos (Supabase) | su proyecto actual | un **segundo proyecto** |
| Cómo se reconoce | normal | **franja amarilla arriba**: "AMBIENTE DE PRUEBAS" |
| Fotos | su carpeta de Google Drive | la misma carpeta, pero en subcarpetas que empiezan con `pruebas_` |

> ⚠️ Las claves secretas (Secret key / service_role, clave de Drive) **nunca** se mandan por chat, WhatsApp ni captura. Solo se pegan en Cloudflare o GitHub, como **Secret**.

---

## Parte 1 · Supabase: la base de pruebas

1. Entre a **https://supabase.com** con la misma cuenta de siempre.
2. Toque **New project**:
   - **Name:** `taller-distrilogico-pruebas`
   - **Database Password:** **Generate a password**. 📋 Guárdela.
   - **Region:** *East US (North Virginia)*.
   - **Plan:** Free (el plan gratis permite 2 proyectos).
3. **Create new project** y espere 1 a 2 minutos.
4. **SQL Editor → New query.** Abra en GitHub `base_de_datos/INSTALAR_TODO.sql` → botón **Raw** → copie todo → péguelo → **Run**.
   - Ese archivo ya trae **todos** los scripts (del 001 al último). No hace falta correr los números uno por uno.
   - Si sale el aviso de *destructive operations*, toque **Run query**.
5. (Opcional) **New query** → pegue `base_de_datos/900_datos_ejemplo.sql` → **Run**. Carga unidades, técnicos y datos de ejemplo para practicar.
6. **Authentication → Sign In / Providers:** desactive **Allow new users to sign up** y, en **Email**, desactive **Confirm email**. Guarde.
7. **Authentication → Users → Add user → Create new user:**
   - **Email:** `admin@taller.local` · **Password:** una nueva (📋 anótela) · marque **Auto Confirm User** → **Create user**.
8. **SQL Editor → New query** → pegue y toque **Run**:
   ```sql
   update usuarios set rol = 'maestro', activo = true, nombre_completo = 'Maestro (pruebas)'
   where correo = 'admin@taller.local';
   ```
9. **Project Settings → API Keys** (o *Data API*). 📋 Anote de **este proyecto de pruebas**:
   - **Project URL**
   - **Publishable key** (o *anon public*)
   - **Secret key** (o *service_role*) ⚠️ secreta

---

## Parte 2 · Cloudflare: las variables del ambiente de pruebas

Cloudflare publica sola una copia por cada rama de GitHub que no sea `main` (se llaman *Preview*). Solo hay que decirle qué base usar.

1. **https://dash.cloudflare.com** → **Workers & Pages** → su proyecto `taller-distrilogico`.
2. **Settings → Variables and Secrets.** Arriba elija el ambiente **Preview** (no *Production*).
3. Toque **Add** y cree estas variables (en **Preview**):

   | Nombre | Tipo | Valor |
   |---|---|---|
   | `VITE_SUPABASE_URL` | Text | Project URL **de pruebas** |
   | `VITE_SUPABASE_ANON_KEY` | Text | Publishable key **de pruebas** |
   | `SUPABASE_URL` | Text | Project URL **de pruebas** |
   | `SUPABASE_SERVICE_ROLE_KEY` | **Secret** | Secret key **de pruebas** |
   | `NODE_VERSION` | Text | `22` |
   | `VITE_AMBIENTE` | Text | `pruebas` (pone la franja amarilla) |
   | `AMBIENTE` | Text | `pruebas` (separa las fotos) |
   | `FOTOS_DRIVE_URL` | Text | la **misma** que tiene en Production |
   | `FOTOS_DRIVE_CLAVE` | **Secret** | la **misma** que tiene en Production |

   > Si no quiere fotos en pruebas, no ponga las dos últimas: la página avisará que falta conectar las fotos y todo lo demás funciona.
   > Los avisos al celular (`VAPID_PUBLICA`, `VAPID_PRIVADA`, `AVISOS_CLAVE`) se agregan después, con la guía `docs/AVISOS_CELULAR.md`. Sin ellos la campanita funciona igual.
4. Toque **Save**.
5. **Settings → Builds → Branch control** (o *Builds & deployments*):
   - **Production branch:** `main` (no lo cambie).
   - **Preview branch:** elija **Custom branches** y en *Include* escriba `pruebas`. Guarde.

---

## Parte 3 · GitHub: la rama `pruebas`

1. Abra su repositorio en GitHub.
2. Arriba a la izquierda toque el botón de la rama (dice **main**).
3. Escriba `pruebas` y toque **Create branch pruebas from main**.
4. Cloudflare empieza a publicar solo. En 2 o 3 minutos abra **https://pruebas.taller-distrilogico.pages.dev**.
5. Ingrese con `admin` y la contraseña del paso 1.7. Debe ver la **franja amarilla**.

**Para que la base de pruebas no se pause** (Supabase pausa los proyectos gratis sin uso):
1. GitHub → **Settings → Secrets and variables → Actions → New repository secret**.
2. Cree:
   | Name | Secret |
   |---|---|
   | `PRUEBAS_SUPABASE_URL` | Project URL de pruebas |
   | `PRUEBAS_SUPABASE_ANON_KEY` | Publishable key de pruebas |
3. La tarea diaria *Mantener activa la base* ya consulta las dos bases.

---

## Parte 4 · Datos para probar

- La base de pruebas empieza **vacía** (o con los datos de ejemplo del paso 1.5).
- Para tener sus **catálogos reales** (vehículos, técnicos, proveedores, artículos…):
  1. En la página **original**: **Maestros** → cada catálogo → **Plantilla con los datos actuales**.
  2. En la página de **pruebas**: **Maestros** → el mismo catálogo → **Cargar plantilla** con ese archivo.
- Los **usuarios** se crean aparte en pruebas (**Maestros → Usuarios**). Use contraseñas distintas a las reales.
- **No instale** la página de pruebas en los celulares del personal: ábrala solo en el navegador.

---

## Parte 5 · Cómo se trabaja cada entrega (todas las veces)

Cuando reciba un **zip** y un **script SQL** nuevo:

**A. Primero en pruebas**
1. GitHub → cambie la rama a **pruebas** (botón de rama arriba a la izquierda).
2. **Add file → Upload files** → arrastre las carpetas del zip → abajo deje marcado *Commit directly to the pruebas branch* → **Commit changes**.
3. Supabase → proyecto **de pruebas** → **SQL Editor** → pegue el script nuevo → **Run**.
4. Espere 2 o 3 minutos y pruebe en **https://pruebas.taller-distrilogico.pages.dev**.

**B. Si todo está bien, pasarlo a la original**
1. GitHub → pestaña **Pull requests → New pull request**.
2. Arriba elija **base: main** ← **compare: pruebas** → **Create pull request** → **Create pull request**.
3. Toque **Merge pull request → Confirm merge**. Cloudflare publica la original sola.
4. Supabase → proyecto **original** → **SQL Editor** → pegue **el mismo script** → **Run**.

**Si algo salió mal en pruebas:** no haga la parte B. Mándeme una captura del error y lo corrijo.

> Si alguna vez sube algo directo a `main`, ponga al día la rama de pruebas con un pull request al revés: **base: pruebas** ← **compare: main** → *Merge*.

---

## Preguntas rápidas

- **¿Puedo romper la original probando?** No. Son otra base y otra dirección.
- **¿Cuesta algo?** No: Supabase permite 2 proyectos gratis y Cloudflare publica las ramas gratis.
- **¿Y si la base de pruebas se pausó?** Supabase → el proyecto → **Restore project**. Tarda un par de minutos.
- **¿Y si quiero empezar de cero en pruebas?** Supabase → proyecto de pruebas → **Project Settings → General → Delete project** y repita la Parte 1. (Esto borra solo la base de pruebas, nunca la original: fíjese bien en el nombre.)
