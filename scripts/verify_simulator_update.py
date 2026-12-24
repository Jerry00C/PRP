#!/usr/bin/env python3
"""Verify replacement installation preserves existing simulator business databases."""
import argparse,subprocess,sqlite3,hashlib,json,time,uuid
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--device',required=True);p.add_argument('--app',required=True);args=p.parse_args()
def sim(*parts,check=True):return subprocess.run(['xcrun','simctl',*parts],check=check,capture_output=True,text=True).stdout.strip()
def collect():
    container=Path(sim('get_app_container',args.device,'com.personal.prp','data'))
    support=container/'Library/Application Support/PRP'
    files=[support/'prp.sqlite']
    for f in (support/'ui-tests').glob('*.sqlite'):
        try:uuid.UUID(f.stem);files.append(f)
        except ValueError:pass
    snapshots={};counts={'sessions':0,'intakes':0,'weights':0};candidate=None
    for f in files:
        if not f.exists():continue
        c=sqlite3.connect(f.as_uri()+'?mode=ro',uri=True);c.execute('BEGIN')
        tables=[r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")]
        data={t:c.execute('SELECT * FROM "'+t+'" ORDER BY rowid').fetchall() for t in tables}
        snapshots[str(f.relative_to(support))]=hashlib.sha256(json.dumps(data,sort_keys=True).encode()).hexdigest()
        for table,key in [('workout_sessions','sessions'),('meal_intakes','intakes'),('body_weight_entries','weights')]:counts[key]+=len(data.get(table,[]))
        if data.get('body_weight_entries') and f.parent.name=='ui-tests':candidate=f.stem
        c.close()
    return snapshots,counts,candidate
sim('boot',args.device,check=False)
sim('bootstatus',args.device,'-b')
sim('terminate',args.device,'com.personal.prp',check=False)
before,counts,candidate=collect()
assert candidate and counts['weights'] and counts['sessions'] and counts['intakes'],'Run acceptance fixtures before replacement verification'
sim('install',args.device,str(Path(args.app).resolve()))
sim('launch',args.device,'com.personal.prp','--ui-test-id',candidate)
time.sleep(2)
after,after_counts,_=collect()
assert before==after and counts==after_counts,'Database data changed during replacement installation'
print(json.dumps({'result':'PASS','databases_preserved':len(before),'record_counts':counts,'relaunch_verified':True},indent=2))
