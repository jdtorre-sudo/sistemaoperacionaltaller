// 107: consultas automáticas solo mientras la pantalla está a la vista.
// Si la pestaña queda abierta detrás de otra ventana (o el celular con la pantalla apagada), no consulta
// la base. Al volver a mirarla se actualiza enseguida si ya pasó el intervalo.
export function cadaVisible(fn: () => void, ms: number): () => void {
  let ultimo = Date.now()
  const visible = () => document.visibilityState === 'visible'
  const tick = () => { if (visible()) { ultimo = Date.now(); fn() } }
  const t = window.setInterval(tick, ms)
  const alVolver = () => { if (visible() && Date.now() - ultimo >= ms) { ultimo = Date.now(); fn() } }
  document.addEventListener('visibilitychange', alVolver)
  return () => { window.clearInterval(t); document.removeEventListener('visibilitychange', alVolver) }
}
