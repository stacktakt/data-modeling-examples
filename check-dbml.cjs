// Optional independent grammar check when @dbml/core is already installed.
const fs = require('node:fs')
const path = require('node:path')
const { Parser } = require('@dbml/core')
for (const dir of fs.readdirSync(__dirname, {withFileTypes:true}).filter(d=>d.isDirectory() && !d.name.startsWith('.') && d.name !== 'node_modules')) {
  for (const file of fs.readdirSync(path.join(__dirname, dir.name)).filter(f=>f.endsWith('.dbml'))) {
    const p = path.join(dir.name,file)
    const db = new Parser().parse(fs.readFileSync(path.join(__dirname,p),'utf8'),'dbml')
    const tables = db.schemas.flatMap(s=>s.tables)
    if(!tables.length) throw Error('Empty model '+p)
    const ref = require('./catalog.json').reference_architecture
    if (dir.name === ref.id) {
      const names = Object.keys(require('./town-business/catalog.json').tables).sort()
      require('node:assert/strict').deepEqual(tables.map(t=>t.name).sort(), names)
      if (db.schemas.flatMap(s=>s.refs).length !== ref.relationships) throw Error('Unexpected relationship count')
    }
    console.log(p, tables.length, 'tables', db.schemas.flatMap(s=>s.refs).length, 'relationships')
  }
}
