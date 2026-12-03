/**
 * settings.js de Node-RED 5.0 para Emerson Production System (EPS).
 * Basado en el settings.js por defecto de 4.1.18 (sin cambios en las opciones activas de 5.0.10). Versionado en git: no contiene secretos,
 * todo lo sensible llega por variables de entorno desde .env (ver compose.yaml).
 *
 * Este archivo también lo carga /healthcheck.js de la imagen: si falta una variable
 * obligatoria, Node-RED no arranca y el healthcheck falla (falla explícita).
 */

// Variable obligatoria: lanza error con mensaje claro si falta o no cumple la validación
function requireEnv(name, validate, hint) {
    const value = process.env[name];
    if (!value || (validate && !validate(value))) {
        throw new Error(`[settings.js] Variable de entorno ${name} ausente o inválida. ${hint || ''}`.trim());
    }
    return value;
}

const credentialSecret = requireEnv(
    'NR_CREDENTIAL_SECRET',
    (v) => v.length >= 32,
    'Debe tener al menos 32 caracteres (bootstrap.ps1 la genera).'
);

// Login del editor obligatorio (el editor queda expuesto en la red de planta)
const adminUser = requireEnv('NR_ADMIN_USER');
const adminPasswordHash = requireEnv(
    'NR_ADMIN_PASSWORD_HASH',
    (v) => /^\$2[aby]\$\d{2}\$.{53}$/.test(v),
    'Debe ser un hash bcrypt entre comillas simples en .env (bootstrap.ps1 -SetAdminPassword).'
);

// Operación (tipo de estación): define el archivo de flujos que carga esta PC.
// Todas las líneas con la misma operación comparten flows-<operación>.json.
const stationOperation = requireEnv(
    'EPS_OPERATION',
    (v) => /^[a-z0-9]+(-[a-z0-9]+)*$/.test(v),
    'Debe ser un identificador en minúsculas con guiones, p. ej. molding-press.'
);

const validLogLevels = ['fatal', 'error', 'warn', 'info', 'debug', 'trace'];
const logLevel = process.env.NR_LOG_LEVEL || 'info';
if (!validLogLevels.includes(logLevel)) {
    throw new Error(`[settings.js] NR_LOG_LEVEL inválido: ${logLevel}. Valores: ${validLogLevels.join(', ')}`);
}

module.exports = {
    // Flujos de la operación de esta estación en /data (bind mount al repo).
    // Las credenciales quedan en flows-<operación>_cred.json (fuera de git).
    flowFile: `flows-${stationOperation}.json`,
    flowFilePretty: true,

    // Cifra el archivo *_cred.json. Sin este secreto los respaldos de credenciales no sirven.
    credentialSecret: credentialSecret,

    // Puerto fijo dentro del contenedor; el puerto del host se mapea en compose.yaml
    uiPort: 1880,

    // Nodos instalados al construir la imagen (Dockerfile). Lo instalado con el Palette Manager
    // queda en /data/node_modules; si un nodo está en ambos lados, Node-RED usa el de la imagen.
    nodesDir: ['/usr/src/nodes'],

    adminAuth: {
        type: 'credentials',
        users: [{
            username: adminUser,
            password: adminPasswordHash,
            permissions: '*'
        }]
    },

    // httpNodeAuth no se activa: los consumidores actuales de POST /bom no envían autenticación

    diagnostics: {
        enabled: true,
        ui: true,
    },

    runtimeState: {
        enabled: false,
        ui: false,
    },

    // Sin telemetría ni avisos de versión: las versiones se cambian de forma explícita
    telemetry: {
        enabled: false,
        updateNotification: false,
    },

    logging: {
        console: {
            level: logLevel,
            metrics: false,
            audit: false
        }
    },

    exportGlobalContextKeys: false,

    // Contexto: en memoria por defecto; "persistent" en archivo (/data/context) para lo que debe sobrevivir a un
    // reinicio, p. ej. el totalizador de ciclos de la prensa: flow.get('totalizer', 'persistent') (docs/05).
    // Se escribe a disco cada 30 s y al detener Node-RED; backup.ps1 respalda la carpeta.
    contextStorage: {
        default: { module: 'memory' },
        persistent: { module: 'localfilesystem', config: { flushInterval: 30 } }
    },

    externalModules: {
    },

    editorTheme: {
        palette: {
        },
        // El control de versiones es el repo; Projects deshabilitado
        projects: {
            enabled: false
        },
        codeEditor: {
            lib: 'monaco',
            options: {
            }
        },
        markdownEditor: {
            mermaid: {
                enabled: true
            }
        },
        multiplayer: {
            enabled: false
        },
    },

    // Los nodos se instalan con el Palette Manager (actualiza package.json) o editando
    // package.json y reconstruyendo; nunca desde nodos function (quedarían fuera de package.json)
    functionExternalModules: false,
    globalFunctionTimeout: 0,
    functionTimeout: 0,
    functionGlobalContext: {
    },

    debugMaxLength: 1000,
    mqttReconnectTime: 15000,
    serialReconnectTime: 15000,
}
