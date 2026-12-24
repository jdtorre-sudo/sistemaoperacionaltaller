import React from 'react'
import ReactDOM from 'react-dom/client'
import { HashRouter } from 'react-router-dom'
import { registerSW } from 'virtual:pwa-register'
import App from './App'
import { ProveedorSesion } from './lib/sesion'
import { ProveedorToast } from './components/ui'
import Protector from './components/Protector'
import './estilos.css'

registerSW({ immediate: true })

// Ambiente de pruebas (Cloudflare → variable VITE_AMBIENTE = pruebas): franja amarilla fija y título distinto.
const PRUEBAS = import.meta.env.VITE_AMBIENTE === 'pruebas'
if (PRUEBAS) document.title = 'PRUEBAS · ' + document.title
const FranjaPruebas = () => !PRUEBAS ? null : (
  <div data-ambiente-pruebas role="note" className="sticky top-0 z-[9998] bg-amber-400 text-slate-900 text-center text-xs font-black tracking-wide py-1.5 px-3 border-b-2 border-amber-600 print:hidden">
    <i className="fa-solid fa-flask mr-1.5" />AMBIENTE DE PRUEBAS · lo que haga aquí no afecta la página real del taller
  </div>
)

ReactDOM.createRoot(document.getElementById('raiz')!).render(
  <React.StrictMode>
    <HashRouter future={{ v7_startTransition: true, v7_relativeSplatPath: true }}>
      {/* 103: también protegido el inicio de sesión (si falla, aviso con el error en vez de página en blanco) */}
      <Protector completo>
        <ProveedorSesion>
          <ProveedorToast>
            <FranjaPruebas />
            <Protector completo><App /></Protector>
          </ProveedorToast>
        </ProveedorSesion>
      </Protector>
    </HashRouter>
  </React.StrictMode>
)
