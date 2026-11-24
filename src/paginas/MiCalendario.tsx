// Portal del técnico: su calendario, sus saldos y sus solicitudes de vacaciones o días libres.
import { useEffect, useState } from 'react'
import { leerAusencias, leerSaldos, type Ausencia, type Saldo } from '../lib/personal'
import { fN } from '../lib/inventario'
import { Aviso, Cargando, TituloSeccion, useToast } from '../components/ui'
import { Tarjeta } from '../components/TablaKardex'
import { CalendarioPersonal } from '../components/CalendarioPersonal'
import { ListaAusencias, ModalAusencia } from './Personal'

export default function MiCalendario() {
  const toast = useToast()
  const [saldo, setSaldo] = useState<Saldo | null | undefined>(undefined)
  const [lista, setLista] = useState<Ausencia[] | null>(null)
  const [nueva, setNueva] = useState(false)
  const [version, setVersion] = useState(0)
  const cargar = async () => {
    const [s, a] = await Promise.all([leerSaldos(), leerAusencias()])
    setSaldo(s[0] || null); setLista(a); setVersion(v => v + 1)
  }
  useEffect(() => { cargar().catch(() => { setSaldo(null); setLista([]) }) }, [])
  if (saldo === undefined) return <Cargando />
  if (saldo === null) return <Aviso tipo="alerta">Su usuario no está vinculado a una ficha de técnico. Pida al supervisor que lo vincule en Maestros → Usuarios.</Aviso>
  const sv = Number(saldo.vacaciones_ganadas) - Number(saldo.vacaciones_tomadas), sl = Number(saldo.libres_ganados) - Number(saldo.libres_tomados)
  return (
    <section className="space-y-5">
      <TituloSeccion icono="fa-calendar-days" titulo="Calendario y licencias" subtitulo="Sus vacaciones, días libres y permisos. Las solicitudes quedan pendientes hasta que el supervisor las apruebe.">
        <button type="button" className="btn-rojo" onClick={() => setNueva(true)}><i className="fa-solid fa-plane-departure" />Solicitar vacaciones / día libre</button>
      </TituloSeccion>
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-2">
        <Tarjeta k="Saldo de vacaciones" v={fN(sv, 1) + ' días'} s={`ganadas ${fN(saldo.vacaciones_ganadas, 1)} · tomadas ${fN(saldo.vacaciones_tomadas, 1)}`} tono="azul" />
        <Tarjeta k="Vacaciones por aprobar" v={fN(saldo.vacaciones_pendientes, 1)} s="días en solicitudes pendientes" />
        <Tarjeta k="Días libres a favor" v={fN(sl, 1)} s={`por feriados trabajados · tomados ${fN(saldo.libres_tomados, 1)}`} />
        <Tarjeta k="Vacaciones por año" v="15 días" s="días calendario" />
      </div>
      {!saldo.saldo_vacaciones_fecha && <Aviso tipo="info">Saldo provisional: se calcula desde su fecha de ingreso porque el supervisor todavía no registra su saldo de arranque.</Aviso>}
      <CalendarioPersonal propio version={version} />
      <div className="space-y-2">
        <h3 className="font-extrabold text-industrial-navy">Mis solicitudes y ausencias</h3>
        {!lista ? <Cargando /> : <ListaAusencias lista={lista} onAnulada={async () => { toast('Solicitud retirada'); await cargar() }} />}
      </div>
      {nueva && <ModalAusencia onCerrar={() => setNueva(false)} onGuardado={async () => { toast('Solicitud enviada', 'El supervisor la verá en Vacaciones y permisos.'); await cargar() }} />}
    </section>
  )
}
