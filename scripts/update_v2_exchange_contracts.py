#!/usr/bin/env python3
from pathlib import Path
import json,copy
root=Path(__file__).resolve().parents[1]/'Contracts'
def obj(p,optional=()):return dict(type='object',properties=p,required=[k for k in p if k not in optional],additionalProperties=False)
def arr(v):return dict(type='array',items=v,maxItems=20000)
def integer(lo=0,hi=9223372036854775807):return dict(type='integer',minimum=lo,maximum=hi)
def nullable(v):return {'anyOf':[v,{'type':'null'}]}
def ref(n):return {'$ref':'#/$defs/'+n}
def save(p,s):p.write_text(json.dumps(s,ensure_ascii=False,indent=2)+'\n')
for kind in ['week_report','backup']:
 p=root/f'prp_{kind}.schema.json';v1=root/f'prp_{kind}.v1.schema.json'
 if not v1.exists():
  old=json.loads(p.read_text());old['$id']=f'https://prp.local/contracts/prp_{kind}.v1.schema.json';save(v1,old)
plan=json.loads((root/'prp_plan.v2.schema.json').read_text())
report=json.loads((root/'prp_week_report.v1.schema.json').read_text());report['$id']='https://prp.local/contracts/prp_week_report.v2.schema.json';report['properties']['schema_version']={'const':2};d=report['$defs']
# Keep legacy training shapes; namespace every new plan definition.
for name,value in plan['$defs'].items():d['v2_'+name]=json.loads(json.dumps(value).replace('#/$defs/','#/$defs/v2_'))
d['ingredient']['properties']['quantity']=nullable(ref('quantity'))
d['daily_meal']['properties'].update(alternatives=arr(ref('v2_option')),selected_alternative_id={'type':'string','format':'uuid'})
d['daily_meal']['required'].append('alternatives')
d['strength_actual_v2']=obj(dict(weight=nullable(ref('mass')),reps=nullable(integer(0,200)),rir=nullable(integer(0,10)),completed={'type':'boolean'}))
d['timed_actual_v2']=obj(dict(seconds=nullable(integer(0,86400)),distance_meters=nullable(integer(0,1000000)),completed={'type':'boolean'},elapsed_ms=integer(),running_since=nullable(integer()),position=integer(0,1000),segment_start_ms=nullable(integer()),splits=arr(nullable(integer(0,86400))),paces=arr(nullable(integer(60,1800))),done=arr({'type':'boolean'}),average_pace=nullable(integer(60,1800))),optional=('position','segment_start_ms','splits','paces','done','average_pace'))
d['item_actual_v2']={'oneOf':[obj(dict(type={'const':'strength'},sets=arr(ref('strength_actual_v2'))))]+[obj(dict(type={'const':t},record=ref('timed_actual_v2'))) for t in ['cardio','yoga','meditation']]}
uuid={'type':'string','format':'uuid'};date={'type':'string','format':'date'}
d['session_run_v2']=obj(dict(id=uuid,scheduled_id=uuid,date=date,timezone={'type':'string'},prescription=ref('v2_session'),status={'enum':['active','suspended','finished']},started_at=integer(),finished_at=integer(),elapsed_ms=integer(),running_since=integer(),index=integer(0,49),rest_until=integer(),actual=arr(ref('item_actual_v2')),feel={'enum':['easy','steady','hard','loose','tight']}),optional=('finished_at','running_since','rest_until','feel'))
d['scheduled_session_v2']=obj(dict(id=uuid,date=date,prescription=ref('v2_session'),status={'enum':['planned','active','suspended','finished']},run_id=uuid),optional=('run_id',))
states=['not_recorded','rest','incomplete','partial','all_finished']
d['training_status_v2']=obj(dict(state={'enum':states},total=integer(),finished=integer()))
# Budget differences may be negative. Unknown values remain null.
d['budget_v2']=obj({k:nullable({'type':'number'}) for k in ['kcal','protein','carbs','fat']})
r=d['report_day'];r['properties'].update(sessions_v2=arr(ref('session_run_v2')),scheduled_sessions_v2=arr(ref('scheduled_session_v2')),training_status=ref('training_status_v2'),planned_nutrition=ref('nutrition'),dinner_budget=ref('budget_v2'),actual_remaining=ref('budget_v2'),nutrition_incomplete={'type':'boolean'})
r['required']+=['sessions_v2','scheduled_sessions_v2','training_status','nutrition_incomplete']
r['properties']['coverage']['properties']['training']={'enum':states}
# Aggregate daily nutrition has no 100000 per-reference cap.
for value in d['nutrition']['properties'].values():
 for branch in value.get('anyOf',[]):branch.pop('maximum',None)
# Reports cover any user-selected inclusive range; one record per date.
report['properties']['days']['minItems']=1;report['properties']['days']['maxItems']=366
report['$comment']='Days cover period.from..period.to inclusive (1–366 dates, user-selected). V2 always emits typed sessions, schedules and daily completion state; training retains legacy sessions. Dinner alternatives are metadata only; selected drafts and actual records are distinct. plans contains original versioned JSON strings.'
save(root/'prp_week_report.v2.schema.json',report)
backup=json.loads((root/'prp_backup.v1.schema.json').read_text());backup['$id']='https://prp.local/contracts/prp_backup.v2.schema.json';backup.pop('$defs',None);backup['properties']['schema_version']={'const':2};backup['properties']['database_version']={'enum':[7,8,9]}
backup['properties']['tables']['required']=['profiles','app_settings','exercises','foods','plans','plan_versions','mood_entries','workout_templates','workout_template_exercises','workout_target_sets','scheduled_workouts','workout_sessions','session_segments','session_exercises','workout_sets','meal_templates','meal_template_items','daily_nutrition_targets','daily_meals','meal_draft_items','meal_intakes','intake_items','prep_batches','operations','inventory_movements','shopping_items','body_weight_entries','import_jobs','export_jobs','training_days_v2','scheduled_sessions_v2','session_runs_v2','daily_meal_choices_v2','daily_meal_templates_v2']
# Database 9 adds exercise_library and saved_meals; backups from database 7–8 do not have them.
backup['properties']['tables']['minProperties']=len(backup['properties']['tables']['required']);backup['properties']['tables']['maxProperties']=len(backup['properties']['tables']['required'])+2
backup['$comment']='Logical complete database backup. Every table/column is checked against a staged database of the same version (7–9; 8 adds session_runs_v2.feel; 9 adds exercise_library, saved_meals and foods.origin); prescription/actual/options/template JSON strings use internal Codable camelCase. Checksum covers tables, not header. Restore validates typed payloads and foreign keys; schema-1/database-1–6 backups migrate before replacement.'
save(root/'prp_backup.v2.schema.json',backup)
for kind in ['week_report','backup']:
 old=json.loads((root/f'prp_{kind}.v1.schema.json').read_text());new=json.loads((root/f'prp_{kind}.v2.schema.json').read_text())
 # Self-contained dual-version schema; prefix each branch's local definitions.
 defs={}
 for prefix,s in [('legacy',old),('current',new)]:
  raw=json.dumps(s).replace('#/$defs/',f'#/$defs/{prefix}_')
  branch=json.loads(raw);branch.pop('$id',None);branch.pop('$schema',None)
  for key,val in branch.pop('$defs',{}).items():defs[prefix+'_'+key]=val
  defs[prefix]=branch
 wrapper={'$schema':plan['$schema'],'$id':f'https://prp.local/contracts/prp_{kind}.schema.json','$defs':defs,'oneOf':[ref('legacy'),ref('current')]}
 save(root/f'prp_{kind}.schema.json',wrapper)
