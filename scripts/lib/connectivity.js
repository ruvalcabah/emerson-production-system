// Diagnóstico de conectividad que se ejecuta DENTRO del contenedor nodered:
//   docker compose exec -T nodered node - < scripts/lib/connectivity.js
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

function tryRequire(mod) {
    try { return require(mod); } catch (e) { return null; }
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
        const mssql = tryRequire('/data/node_modules/mssql');
        if (!mssql) {
            report('FAIL', 'mssql.login', 'módulo mssql no instalado (nr-install.ps1 -Sync)');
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

    // ─── TimescaleDB con el rol de aplicación ────────────────────────────────
    const pg = tryRequire('/data/node_modules/pg');
    if (!pg) {
        report('FAIL', 'pg.app', 'módulo pg no instalado (nr-install.ps1 -Sync)');
    } else {
        const client = new pg.Client({
            host: env.PG_APP_HOST, port: Number(env.PG_APP_PORT), database: env.PG_DATABASE,
            user: env.PG_APP_USER, password: env.PG_APP_PASSWORD, connectionTimeoutMillis: 5000,
        });
        try {
            await client.connect();
            const r = await client.query(`SELECT current_user AS usr,
                (SELECT rolsuper FROM pg_roles WHERE rolname = current_user) AS is_super,
                (SELECT extversion FROM pg_extension WHERE extname = 'timescaledb') AS tsdb,
                has_schema_privilege('app', 'USAGE') AS app_usage,
                has_schema_privilege('app', 'CREATE') AS app_create`);
            const row = r.rows[0];
            report('OK', 'pg.app.login', `user=${row.usr} timescaledb=${row.tsdb}`);
            if (row.is_super || row.app_create) report('FAIL', 'pg.app.privileges', `privilegios excesivos (super=${row.is_super}, create en app=${row.app_create})`);
            else if (!row.app_usage) report('FAIL', 'pg.app.privileges', 'sin USAGE en el esquema app');
            else report('OK', 'pg.app.privileges', 'no superusuario, USAGE en app, sin CREATE');
        } catch (e) {
            report('FAIL', 'pg.app.login', `${e.code || ''} ${e.message}`);
        } finally {
            await client.end().catch(() => {});
        }
    }

    process.exit(results.includes('FAIL') ? 1 : 0);
}

main().catch((e) => { console.log(`FAIL internal ${e.stack}`); process.exit(1); });
