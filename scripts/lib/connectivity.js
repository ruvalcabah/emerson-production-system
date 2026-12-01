// Diagnóstico de conectividad que se ejecuta DENTRO del contenedor node-red:
//   docker compose exec -T node-red node - < scripts/lib/connectivity.js
// Usa los mismos módulos que los config nodes (mssql de mssql-plus, pg de postgresql).
// Imprime una línea por prueba: "OK|FAIL|SKIP <prueba> <detalle>". Código de salida 1 si algo falla.
'use strict';
const dns = require('dns').promises;
const net = require('net');

const env = process.env;
const results = [];
const report = (status, name, detail) => { results.push(status); console.log(`${status} ${name} ${detail || ''}`); };
const withTimeout = (p, ms, what) => Promise.race([p, new Promise((_, rej) => setTimeout(() => rej(new Error(`timeout ${ms} ms (${what})`)), ms))]);

function tcpProbe(host, port, ms) {
    return new Promise((resolve, reject) => {
        const s = net.connect({ host, port: Number(port) });
        const t = setTimeout(() => { s.destroy(); reject(new Error(`timeout ${ms} ms`)); }, ms);
        s.once('connect', () => { clearTimeout(t); s.end(); resolve(); });
        s.once('error', (e) => { clearTimeout(t); reject(e); });
    });
}

// Busca el módulo donde lo instala el Dockerfile y, si no, donde lo deja el Palette Manager
function tryRequire(mod) {
    for (const base of ['/usr/src/nodes/node_modules/', '/data/node_modules/']) {
        try { return require(base + mod); } catch (e) { /* siguiente ruta */ }
    }
    return null;
}

async function main() {
    const skipLogin = env.CHECK_SKIP_MSSQL_LOGIN === '1';

    // ─── Proxy ───────────────────────────────────────────────────────────────
    const proxy = ['HTTP_PROXY', 'HTTPS_PROXY'].filter((k) => env[k]).join(',');
    report('OK', 'proxy', proxy ? `variables definidas: ${proxy}` : 'sin proxy configurado');

    // ─── SQL Server: DNS → TCP → login ───────────────────────────────────────
    const host = env.MSSQL_HOST, port = env.MSSQL_PORT || '1433';
    let tcpOk = false;
    if (!host) {
        report('FAIL', 'mssql.dns', 'MSSQL_HOST vacío');
    } else {
        try {
            const addrs = net.isIP(host) ? [{ address: host }] : await withTimeout(dns.lookup(host, { all: true }), 5000, 'dns');
            report('OK', 'mssql.dns', `${host} -> ${addrs.map((a) => a.address).join(', ')}`);
            try {
                await tcpProbe(host, port, 5000);
                tcpOk = true;
                report('OK', 'mssql.tcp', `${host}:${port} acepta conexiones`);
            } catch (e) {
                report('FAIL', 'mssql.tcp', `${host}:${port} ${e.code || ''} ${e.message} (¿firewall, VPN o puerto?)`);
            }
        } catch (e) {
            report('FAIL', 'mssql.dns', `${host} ${e.code || ''} ${e.message} (¿DNS corporativo/VPN? pruebe con la IP)`);
        }
    }
    if (skipLogin) {
        report('SKIP', 'mssql.login', 'omitido (-SkipMssqlLogin)');
    } else if (!tcpOk) {
        report('SKIP', 'mssql.login', 'sin conexión TCP');
    } else {
        const mssql = tryRequire('mssql');
        if (!mssql) {
            report('FAIL', 'mssql.login', 'módulo mssql no instalado (reconstruir la imagen: docker compose up -d --build node-red)');
        } else {
            const pool = new mssql.ConnectionPool({
                server: host, port: Number(port), database: env.MSSQL_DATABASE,
                user: env.MSSQL_USER, password: env.MSSQL_PASSWORD,
                options: { encrypt: true, trustServerCertificate: true },
                connectionTimeout: 10000, requestTimeout: 10000,
            });
            try {
                await pool.connect();
                const r = await pool.request().query('SELECT DB_NAME() AS db, SUSER_SNAME() AS login');
                report('OK', 'mssql.login', `db=${r.recordset[0].db} login=${r.recordset[0].login}`);
            } catch (e) {
                report('FAIL', 'mssql.login', `${e.code || ''} ${e.message}`);
            } finally {
                await pool.close().catch(() => {});
            }
        }
    }

    // ─── Dispositivos de la estación: pares <NOMBRE>_HOST / <NOMBRE>_PORT ──────
    const platformPrefixes = ['MSSQL', 'PG', 'NR', 'NUXT', 'DOCKHAND', 'POSTGRES'];
    const devices = Object.keys(env)
        .filter((k) => k.endsWith('_HOST') && env[k])
        .map((k) => k.slice(0, -'_HOST'.length))
        .filter((name) => !platformPrefixes.includes(name) && env[`${name}_PORT`]);
    if (devices.length === 0) report('SKIP', 'devices', 'sin pares <NOMBRE>_HOST/_PORT en .env');
    for (const name of devices) {
        const host = env[`${name}_HOST`], port = env[`${name}_PORT`];
        try {
            await tcpProbe(host, port, 3000);
            report('OK', `device.${name.toLowerCase()}`, `${host}:${port} acepta conexiones`);
        } catch (e) {
            report('FAIL', `device.${name.toLowerCase()}`, `${host}:${port} ${e.code || ''} ${e.message} (¿encendido, misma red, IP/puerto?)`);
        }
    }

    // ─── TimescaleDB (mismas variables que el config node de PostgreSQL) ─────
    const pg = tryRequire('pg');
    if (!pg) {
        report('FAIL', 'pg', 'módulo pg no instalado (reconstruir la imagen: docker compose up -d --build node-red)');
    } else {
        const client = new pg.Client({
            host: env.PG_HOST, port: Number(env.PG_PORT), database: env.PG_DATABASE,
            user: env.PG_USER, password: env.PG_PASSWORD, connectionTimeoutMillis: 5000,
        });
        try {
            await client.connect();
            const r = await client.query(`SELECT current_user AS usr,
                (SELECT extversion FROM pg_extension WHERE extname = 'timescaledb') AS tsdb`);
            const row = r.rows[0];
            if (row.tsdb) report('OK', 'pg.login', `user=${row.usr} timescaledb=${row.tsdb}`);
            else report('FAIL', 'pg.timescaledb', `user=${row.usr}: extensión timescaledb no instalada (¿corrió timescaledb-dbmate?)`);
        } catch (e) {
            report('FAIL', 'pg.login', `${e.code || ''} ${e.message}`);
        } finally {
            await client.end().catch(() => {});
        }
    }

    process.exit(results.includes('FAIL') ? 1 : 0);
}

main().catch((e) => { console.log(`FAIL internal ${e.stack}`); process.exit(1); });
