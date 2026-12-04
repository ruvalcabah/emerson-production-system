import { defineStore } from 'pinia'

// Solo en modo desarrollo: usuarios y roles simulados para el módulo de gestión de usuarios y para probar permisos
// con el selector Dev ("Simular usuario") y el inicio de sesión simulado (usuario/contraseña o gafete). Se guardan
// en el navegador; nunca llegan a la base.
export interface DevUser extends AppUser {
  /** Contraseña simulada (solo desarrollo, en el navegador) */
  password: string
}

const now = () => new Date().toISOString()

const role = (roleId: string, name: string, description: string, permissions: Permission[], escalationLevel: number): AppRole =>
  ({ roleId, name, description, permissions, escalationLevel, system: true, userCount: 0, updatedAt: now() })
const seedRoles = (): AppRole[] => [
  role('LINE_LEAD', 'Line lead', 'Leads its line on the floor: first support for the operator', ['bom.edit'], 1),
  role('TECHNICIAN', 'Technician', 'Maintains molds and equipment of its lines: first support for the operator', ['molds.edit'], 1),
  role('SUPERVISOR', 'Supervisor', 'Plans and supervises its assigned lines', ['scheduling.edit', 'molds.edit', 'bom.edit'], 2),
  role('ENGINEER', 'Engineer', 'Process and manufacturing engineering of its lines', ['molds.edit', 'bom.edit'], 3),
  role('QUALITY', 'Quality', 'Quality engineering: scrap review and holds of its lines', [], 3),
  role('MANAGER', 'Manager', 'Manages users and edits every module of its lines', ['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit'], 4),
]

function seedUser(username: string, displayName: string, roleId: string, lines: string[], extra: Partial<DevUser> = {}): DevUser {
  const role = seedRoles().find(r => r.roleId === roleId)!
  const email = `${username.replace(/[^a-z]/g, '')}@example.com`
  return {
    userId: crypto.getRandomValues(new Uint32Array(4)).join('-'), username, displayName, employeeNumber: null, email, badgeId: null,
    roleId, roleName: role.name, permissions: role.permissions, escalationLevel: role.escalationLevel, allLines: false, lines, active: true,
    mustChangePassword: false, locked: false, lockedUntil: null, lastLoginAt: null, createdAt: now(), createdBy: 'dev',
    updatedAt: now(), password: 'temp1234', ...extra,
  }
}

export const useDevUsersStore = defineStore('devUsers', {
  state: () => ({
    roles: seedRoles(),
    users: [] as DevUser[],
    seeded: 0,
  }),
  actions: {
    /** Usuarios de ejemplo con las líneas simuladas de Scheduling */
    seed(lineIds: string[]) {
      // Versión de los datos de ejemplo: al cambiarla se vuelven a sembrar
      if (this.seeded === 3) return
      this.roles = seedRoles()
      const [first = 'SIM-L1', second = 'SIM-L2'] = lineIds
      this.users = [
        seedUser('m.garcia', 'María García', 'MANAGER', [], { allLines: true, employeeNumber: '10021', badgeId: '0A1B2C3D', lastLoginAt: now() }),
        seedUser('j.perez', 'Juan Pérez', 'SUPERVISOR', [first], { employeeNumber: '10458', badgeId: '0A1B2C40', lastLoginAt: now() }),
        seedUser('l.ramirez', 'Luis Ramírez', 'SUPERVISOR', [first, second], { employeeNumber: '10533', mustChangePassword: true }),
        seedUser('r.lopez', 'Rosa López', 'LINE_LEAD', [first], { employeeNumber: '11872', badgeId: '0A1B2C41' }),
        seedUser('c.mendoza', 'Carlos Mendoza', 'TECHNICIAN', [first, second], { employeeNumber: '12304', badgeId: '0A1B2C42' }),
        seedUser('e.navarro', 'Elena Navarro', 'ENGINEER', [first, second], { employeeNumber: '12950' }),
        seedUser('f.ruiz', 'Fernando Ruiz', 'QUALITY', [], { allLines: true, employeeNumber: '13107' }),
        seedUser('a.torres', 'Ana Torres', 'SUPERVISOR', [second], { active: false }),
      ]
      this.seeded = 3
    },
  },
  // En localStorage: no cabe en una cookie (4 KB)
  persist: { storage: piniaPluginPersistedstate.localStorage() },
})
