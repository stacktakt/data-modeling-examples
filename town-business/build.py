"""Emit a portable SQLite script, DBML, data dictionary and exact query results."""
import json
import re
import sqlite3
from pathlib import Path

HERE = Path(__file__).resolve().parent
def read(name):
    return (HERE / name).read_text(encoding="utf-8")

def load():
    # Validation and rebuilding the mart share one transaction.
    return read('warehouse.sql').replace('COMMIT;', read('checks.sql') + '\nCOMMIT;')

def script():
    return read('schema.sql') + read('seed.sql') + load()

def metadata(db):
    tables = {}
    for domain, note, name in re.findall(r'-- @ (.+?) \| (.+)\nCREATE TABLE (\w+)\(',read('schema.sql')):
        fields = []
        for _, field, typ, nn, default, pk in db.execute('PRAGMA table_info('+name+')'):
            fields.append(dict(name=field,type=typ,required=bool(nn or pk),key=pk,default=default))
        refs = {}
        for i,seq,parent,child,col,*_ in db.execute('PRAGMA foreign_key_list('+name+')'):
            if not col:
                col=next(c['name'] for c in tables[parent]['columns'] if c['key']==1)
            edge=refs.setdefault(i,dict(to=parent,local=[],remote=[]))
            edge['local'].append(child)
            edge['remote'].append(col)
        indexes=[]
        for _,idx,unique,origin,_ in db.execute('PRAGMA index_list('+name+')'):
            if origin!='pk':
                cols=[c[2] for c in db.execute('PRAGMA index_info('+idx+')')]
                indexes.append(dict(columns=cols,unique=bool(unique)))
        tables[name]=dict(domain=domain,grain=note,columns=fields,refs=sorted(refs.values(),key=lambda r:r['local']),
                         indexes=sorted(indexes,key=lambda k:k['columns']),rows=db.execute('SELECT count(*) FROM '+name).fetchone()[0])
    assert set(tables)=={t for t, in db.execute("SELECT name FROM sqlite_schema WHERE type='table'")}
    return tables

def cols(names):
    return '('+', '.join(names)+')' if len(names)>1 else names[0]

def diagram(tables):
    lines=['// Town Business | StackTakt | https://stacktakt.com/examples/town-business/',
           '// Synthetic wholesale operations and dimensional warehouse. All money in USD cents.',
           '// See schema.sql for CHECK constraints and checks.sql for batch invariants.',
           '// Following the original two-table exercise? Use the inline snippet at',
           '// https://stacktakt.com/docs/getting-started/connect-an-ai-agent/#review-a-proposed-model-edit','']
    links=[]
    for t,m in tables.items():
        lines.extend(['// '+m['domain']+' | '+m['grain'],'Table '+t+' {'])
        pk=[c['name'] for c in sorted(m['columns'],key=lambda c:c['key']) if c['key']]
        indices=[]
        if len(pk)>1:
            indices.append(cols(pk)+' [pk]')
        for c in m['columns']:
            flags=[]
            if c['key'] and len(pk)==1:flags.append('pk')
            elif c['required']:flags.append('not null')
            if c['default'] is not None:flags.append('default: '+c['default'])
            lines.append('  '+c['name']+' '+c['type'].lower()+(' ['+', '.join(flags)+']' if flags else ''))
        for idx in m['indexes']:
            indices.append(cols(idx['columns'])+(' [unique]' if idx['unique'] else ''))
        if indices:
            lines.append('  indexes {')
            lines.extend('    '+s for s in indices)
            lines.append('  }')
        lines.extend(['}', ''])
        for r in m['refs']:
            links.append('Ref: '+t+'.'+cols(r['local'])+' > '+r['to']+'.'+cols(r['remote']))
    return '\n'.join(lines+links)+'\n'

def results(db):
    out=[]
    for sql in read('queries.sql').strip().split(';'):
        if not sql.strip():continue
        q=db.execute(sql)
        out.append(dict(columns=[c[0] for c in q.description],rows=[list(row) for row in q]))
    return out

def payload(db):
    model=metadata(db)
    cat=dict(title='Town Business',version=1,license='MIT',engine='SQLite 3.37+',currency='USD cents',
             as_of='2026-05-05',synthetic=True,reference='https://stacktakt.com/examples/town-business/',
             tables=model,relationships=sum(len(m['refs']) for m in model.values()),
             lineage={'fact_sales':['orders','order_lines','customer_history','skus','channels'],
                      'fact_cash':['orders','payments','refunds','customer_history'],
                      'fact_fulfillment':['shipments','shipment_lines','order_lines','facilities'],
                      'fact_stock':['receipt_lines','purchase_lines','receipts','shipments','shipment_lines','return_lines','order_lines']})
    return {'model.dbml':diagram(model),'example.sql':script()+'\n'+read('queries.sql'),
            'catalog.json':json.dumps(cat,indent=2)+'\n','expected.json':json.dumps(results(db),indent=2)+'\n'}

if __name__=='__main__':
    con=sqlite3.connect(':memory:')
    con.executescript(script())
    for file,data in payload(con).items():
        (HERE/file).write_text(data,encoding='utf-8')
    print('Built',len(metadata(con)),'tables and',diagram(metadata(con)).count('Ref:'),'relationships')
