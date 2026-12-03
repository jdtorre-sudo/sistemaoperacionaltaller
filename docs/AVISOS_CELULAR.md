# Avisos al celular: configuración (una sola vez por ambiente)

La **campanita** del sistema funciona sola apenas se corre el script `047_avisos.sql`.
Esta guía es para que además **suene el celular** (o la computadora) aunque la página esté cerrada.
Es gratis. Hágalo **primero en el ambiente de pruebas** y, cuando funcione, repítalo en el real (con claves nuevas).

Son 3 partes: (A) generar las claves, (B) guardarlas en Cloudflare, (C) decirle a Supabase que avise a Cloudflare.

> Nunca mande estas claves por chat ni en capturas. Solo se pegan en Cloudflare y en Supabase.

---

## A · Generar las claves (en el sistema)

1. Entre al sistema como **maestro** (en el ambiente que está configurando).
2. **Maestros → Parámetros y clave** → recuadro **Avisos al celular** → **Generar claves**.
3. Aparecen dos claves: `VAPID_PUBLICA` y `VAPID_PRIVADA`. Deje esa pantalla abierta (si sale, se pierden y hay que generar otras).
4. Invente además una **clave de avisos**: 20 letras y números al azar (ej. `k7Qm2xLp9Rt4Vw8Zb3Nd`). Anótela; la usará en B y en C.

## B · Cloudflare

1. **dash.cloudflare.com → Workers & Pages →** `taller-distrilogico` **→ Settings → Variables and Secrets**.
2. Elija el ambiente: **Preview** si es pruebas, **Production** si es la página real.
3. **Add**, una por una:

   | Nombre | Tipo | Valor |
   |---|---|---|
   | `VAPID_PUBLICA` | Text | la clave pública del paso A |
   | `VAPID_PRIVADA` | **Secret** | la clave privada del paso A |
   | `AVISOS_CLAVE` | **Secret** | la clave de avisos que inventó |

4. **Save**. Luego **Deployments → (el último de ese ambiente) → ⋯ → Retry deployment** para que tome las variables.

## C · Supabase: avisar a Cloudflare cuando hay un aviso nuevo

1. **supabase.com →** el proyecto del mismo ambiente (pruebas o real) **→ Database → Webhooks** (si pide, toque **Enable webhooks**).
2. **Create a new hook**:
   - **Name:** `avisos_celular`
   - **Table:** `notificaciones`
   - **Events:** marque solo **Insert**
   - **Type:** **HTTP Request**
   - **Method:** `POST`
   - **URL:** `https://pruebas.taller-distrilogico.pages.dev/api/avisos` (pruebas) o `https://taller-distrilogico.pages.dev/api/avisos` (real; o su dominio propio + `/api/avisos`)
   - **HTTP Headers → Add new header:** nombre `x-clave-avisos`, valor = la clave de avisos que inventó.
3. **Create webhook**.

## D · Probar

1. En el celular abra el sistema (en iPhone: primero **Compartir → Agregar a pantalla de inicio** y ábralo desde ese ícono).
2. Toque la **campanita → Recibir avisos en este equipo → Permitir**.
3. Desde otra cuenta mándese un **mensaje privado** en el chat. Debe sonar el celular en unos segundos.
4. Si no suena:
   - La campanita dice *“todavía no están configurados”* → falta B (o el *Retry deployment*).
   - En Supabase → **Database → Webhooks → avisos_celular** vea los últimos envíos: **401** = la clave del encabezado no es igual a `AVISOS_CLAVE`; **500** = falta alguna variable en Cloudflare.
   - Si cambió las claves VAPID, cada persona debe volver a tocar *Recibir avisos en este equipo*.
