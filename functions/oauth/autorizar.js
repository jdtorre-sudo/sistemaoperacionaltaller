// Conector de asistentes (MCP), solo lectura. La lógica está en lib_servidor/mcp.js.
import { autorizar } from '../../lib_servidor/mcp.js'
export const onRequest = ({ request, env }) => autorizar(request, env)
