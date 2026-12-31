# Fotos del sistema en Google Drive · guía paso a paso

Se hace **una sola vez** (unos 15 minutos). Después las fotos se guardan solas en el Drive del Gmail del taller, en la carpeta **Fotos Taller Distrilogico**, ordenadas así:

```
Fotos Taller Distrilogico / ot / 2026 / 11 / OT-2026-00001 / retirado / foto.jpg
                          / compras / … / SC-2026-00012 / envio
                          / actas / … / AR-2026-00034 / llantas
                          / flota / … / DP176 / unidad
                          / rescates · caja
```

## Paso 1 · Crear el programa de Google
1. Entre a **https://script.google.com** con el **Gmail del taller** (el que se usará para las fotos).
2. Toque **Nuevo proyecto**. Arriba, cámbiele el nombre a **Fotos Taller**.
3. Borre todo lo que aparece en el editor y pegue el contenido del archivo **`Codigo.gs`** (está en esta misma carpeta).
4. En la línea `const CLAVE = 'CAMBIE-ESTA-CLAVE-POR-UNA-LARGA';` cambie el texto entre comillas por una **clave larga** inventada por usted (por ejemplo, 30 letras y números mezclados). **Anótela**: la usará en el paso 3. No la comparta por chat ni correo.
5. Toque el ícono de **Guardar** (disquete).

## Paso 2 · Publicarlo como aplicación web
1. Arriba a la derecha toque **Implementar → Nueva implementación**.
2. En **Seleccionar tipo** (engranaje) elija **Aplicación web**.
3. Complete:
   - **Descripción:** Fotos del taller
   - **Ejecutar como:** **Yo** (el Gmail del taller)
   - **Quién tiene acceso:** **Cualquier usuario**
4. Toque **Implementar**. Google pide **Autorizar acceso**: elija el Gmail del taller → si aparece “Google no verificó esta app”, toque **Configuración avanzada → Ir a Fotos Taller (no seguro)** → **Permitir**. (Es su propio programa: solo puede tocar el Drive de ese Gmail.)
5. Copie la **URL de la aplicación web** (termina en `/exec`).
6. Para comprobar: pegue esa URL en el navegador. Debe decir `{"ok":true,"mensaje":"Servicio de fotos del taller activo."}`.

> “Cualquier usuario” no deja que cualquiera vea las fotos: sin la clave del paso 1 el programa no entrega ni guarda nada. Solo el sistema la conoce.

## Paso 3 · Conectarlo en Cloudflare
1. Cloudflare → **Workers & Pages** → su proyecto → **Settings → Variables and Secrets**.
2. Agregue (para **Production**):
   - `FOTOS_DRIVE_URL` · tipo **Text** · valor: la URL del paso 2.5.
   - `FOTOS_DRIVE_CLAVE` · tipo **Secret** · valor: la clave del paso 1.4.
3. Guarde y vaya a **Deployments → Retry deployment** (o suba cualquier cambio) para que tome las variables.

## Paso 4 · Probar
1. Abra una OT → segmento 1 → **Agregar foto**. Debe verse la miniatura.
2. En Google Drive del Gmail del taller aparece la carpeta **Fotos Taller Distrilogico** con la foto.

## Si algo falla
| Mensaje | Qué hacer |
|---|---|
| “Falta conectar el almacenamiento de fotos” | Faltan `FOTOS_DRIVE_URL` o `FOTOS_DRIVE_CLAVE` en Cloudflare, o no se volvió a publicar. |
| “Clave no válida” | La clave del programa (paso 1.4) y la de Cloudflare no son iguales. |
| “Google Drive no respondió bien (Google respondió …)” | Desde el 134 el sistema reintenta 3 veces y después muestra **lo que dijo Google** entre paréntesis. Según ese texto: **«Iniciar sesión», «acceso» o «permiso»** → en el paso 2.3 “Quién tiene acceso” no quedó en **Cualquier usuario** (Implementar → Administrar implementaciones → ✏️ → corregir → Implementar). **«autorización» o «Authorization is required»** → abra el programa en script.google.com, ejecute la función `doGet` una vez y acepte los permisos con el Gmail del taller (pasa si se cambió la contraseña de ese Gmail o se quitó el acceso). **«demasiadas veces», «too many times» o «cuota»** → Google llegó a su límite del día; se libera solo al día siguiente. **«almacenamiento» o «storage»** → el Drive del Gmail del taller está lleno (Google Drive → Almacenamiento). Para ver los errores con detalle: script.google.com → el programa → **Ejecuciones**. |
| Cambié el código del programa y no toma el cambio | **Implementar → Administrar implementaciones → ✏️ → Versión: Nueva versión → Implementar** (la URL no cambia). |

## Cuidados
- No borre ni mueva la carpeta **Fotos Taller Distrilogico**.
- Las fotos ocupan unos 150 KB cada una: 15 GB alcanzan para unas 100.000.
- Para ver cuánto lleva: Google Drive → **Almacenamiento**. Si se llena, Google One vende 100 GB por unos 2 dólares al mes y no hay que cambiar nada del sistema.
- **Foto obligatoria del repuesto retirado:** cuando las fotos ya funcionen, en Maestros → Parámetros cambie `exigir_foto_repuesto_retirado` a `si`.
