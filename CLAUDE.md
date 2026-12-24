# Reglas del proyecto (taller Distrilógico)

- **Manuales siempre al día:** todo cambio de funcionalidad (pantalla, regla, rol, permiso, parámetro, cálculo o flujo) debe actualizar en el mismo commit:
  - `src/lib/manual.ts` (manual de usuarios por rol: fichas cortas con para qué, flujo, pasos y consejos),
  - `docs/MANUAL_MAESTRO.md` (toda la lógica: roles, aprobaciones, parámetros, cálculos, historia de decisiones y pendientes),
  - `src/lib/bitacora.ts` (bitácora de cambios que ve el maestro: agregar arriba la entrega con fecha, SQL y qué se añadió, quitó o arregló),
  - y, si aplica, `LEEME.md` (scripts a ejecutar y cómo probar), `docs/ENTREGA_TECNICA.md` y `docs/DICCIONARIO_DATOS.md`.
- El usuario no es programador: textos en español sencillo.
- Entregas: SQL nuevo numerado en `base_de_datos/` + zip con **solo los archivos cambiados** (GitHub web acepta máximo 100).
- Nada se borra en la base: se anula con motivo.
