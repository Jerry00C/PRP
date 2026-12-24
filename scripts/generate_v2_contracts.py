#!/usr/bin/env python3
"""Generate the V2 plan contract and explicitly labelled acceptance fixture."""
import json,copy,uuid,sys
from pathlib import Path
from datetime import date,timedelta
root=Path(__file__).resolve().parents[1]/'Contracts'
def obj(props):return dict(type='object',properties=props,required=list(props),additionalProperties=False)
def arr(item,lo=0,hi=30):return dict(type='array',items=item,minItems=lo,maxItems=hi)
def integer(lo,hi):return dict(type='integer',minimum=lo,maximum=hi)
def string(hi=100,lo=0):return dict(type='string',minLength=lo,maxLength=hi)
def ref(name):return {'$ref':'#/$defs/'+name}
def nullable(value):return {'anyOf':[value,{'type':'null'}]}
def opt(o,extra):
 # Additive optional fields (2026-11-20): may be omitted or null; not part of the content hash when absent.
 o['properties'].update(extra);return o
pace=nullable(integer(60,1800));cue=nullable(string(200))
def uid(name):return str(uuid.uuid5(uuid.NAMESPACE_URL,'PRP-V2-TEST:'+name))
v1=json.loads((root/'prp_plan.schema.json').read_text());defs=copy.deepcopy(v1['$defs'])
defs={k:defs[k] for k in ['nutrition','mass','quantity','food','ingredient']}
defs['ingredient']['properties']['quantity']=nullable(ref('quantity'))
uuid_schema={'type':'string','format':'uuid'};day={'type':'string','format':'date','pattern':r'^\d{4}-\d{2}-\d{2}$'};time={'type':'string','pattern':r'^([01][0-9]|2[0-3]):[0-5][0-9]$'}
defs['reps_range']=obj({'min':integer(1,200),'max':integer(1,200)})
defs['seconds_range']=obj({'min':integer(1,86400),'max':integer(1,86400)})
defs['strength_set']=obj({'reps':ref('reps_range'),'weight':nullable(ref('mass')),'rir':nullable(integer(0,10)),'rest_seconds':integer(0,1800)})
defs['strength']=obj({'exercise_id':uuid_schema,'name':string(100,1),'equipment':string(),'load_basis':{'enum':['total','one_dumbbell','bodyweight','other']},'sets':arr(ref('strength_set'),1,20)})
defs['stage']=opt(obj({'name':string(100,1),'seconds':integer(1,86400),'intensity':string(500)}),{'target_pace_sec_per_km':pace,'cue':cue})
defs['intervals']=obj({'repeats':integer(1,100),'stages':arr(ref('stage'),1,100)})
defs['cardio']=opt(obj({'name':string(100,1),'duration_seconds':ref('seconds_range'),'distance_meters':nullable(integer(1,1000000)),'intensity':string(500),'intervals':nullable(ref('intervals'))}),{'target_pace_sec_per_km':pace,'cue':cue})
defs['yoga_step']=opt(obj({'name':string(100,1),'seconds':nullable(integer(1,86400))}),{'cue':cue})
defs['yoga']=obj({'name':string(100,1),'duration_seconds':ref('seconds_range'),'steps':arr(ref('yoga_step'),1,100)})
defs['meditation']=obj({'name':string(100,1),'duration_seconds':ref('seconds_range'),'method':string(1000)})
defs['item']={'oneOf':[obj({'id':uuid_schema,'phase':{'enum':['warmup','main','cooldown']},'type':{'const':t},t:ref(t)}) for t in ['strength','cardio','yoga','meditation']]}
defs['session']=opt(obj({'id':uuid_schema,'name':string(100,1),'planned_start':nullable(time),'items':arr(ref('item'),1,50)}),{'summary':nullable(string(300))})
defs['training']=obj({'anchor_date':day,'cycle_length':integer(1,31),'days':arr(obj({'sessions':arr(ref('session'),0,10)}),1,31)})
defs['option']=obj({'id':uuid_schema,'title':string(100,1),'items':arr(ref('ingredient'))})
defs['meal']=obj({'slot_id':string(50,1),'title':string(100,1),'time':{'anyOf':[time,{'const':'FLEXIBLE'}],'$comment':'FLEXIBLE is accepted by the app only for slot_id dinner'},'items':arr(ref('ingredient')),'alternatives':arr(ref('option'),0,10),'selected_alternative_id':nullable(uuid_schema)})
defs['targets']=obj({k:nullable(dict(type='number',minimum=0,maximum=10000)) for k in ['kcal','protein','carbs','fat']})
defs['diet_day']=obj({'date':day,'targets':ref('targets'),'meals':arr(ref('meal'),1,10)})
props=copy.deepcopy(v1['properties']);props['schema_version']={'const':2};props['training']=ref('training');props['diet']=obj({'food_definitions':arr(ref('food'),0,500),'days':arr(ref('diet_day'),1,366)})
schema={'$schema':v1['$schema'],'$id':'https://prp.local/contracts/prp_plan.v2.schema.json','title':'prp_plan V2','$comment':'Actual Swift parser additionally checks ranges, references, daily coverage, IDs, intervals and revision/state conflicts. All fields required; nullable values explicit.','$defs':defs,**obj(props)}
(root/'prp_plan.v2.schema.json').write_text(json.dumps(schema,ensure_ascii=False,indent=2)+'\n')
start=date.fromisoformat(sys.argv[1] if len(sys.argv)>1 else date.today().isoformat())
example={k:copy.deepcopy(v) for k,v in json.loads((root/'sample_plan.json').read_text()).items() if k not in ['training','diet']}
example.update(schema_version=2,plan_id=uid('plan'),revision=1,base_revision=0,effective_from=str(start),effective_to=str(start+timedelta(days=6)),exported_at=str(start)+'T00:00:00Z')
def span(a,b=None):return {'min':a,'max':a if b is None else b}
def item(name,t,payload,phase='main'):return {'id':uid(name),'phase':phase,'type':t,t:payload}
def session(name,at,items):return {'id':uid(name),'name':'TEST ONLY · '+name,'planned_start':at,'items':items}
run=item('morning run','cardio',dict(name='TEST · Run',duration_seconds=span(3000,3600),distance_meters=None,intensity='Test description only; choose suitable intensity',intervals=None))
strength=item('strength','strength',dict(exercise_id=uid('squat'),name='TEST · Squat',equipment='bodyweight / optional load',load_basis='total',sets=[dict(reps=span(8,12),weight=None,rir=3,rest_seconds=90),dict(reps=span(8,12),weight={'milligrams':0},rir=None,rest_seconds=90)]))
interval=item('interval','cardio',dict(name='TEST · Intervals',duration_seconds=span(900),distance_meters=None,intensity='Illustrative only',intervals={'repeats':3,'stages':[dict(name='Easy',seconds=180,intensity='easy test stage'),dict(name='Brisk',seconds=120,intensity='brisk test stage')]}))
yoga=item('yoga','yoga',dict(name='TEST · Yoga flow',duration_seconds=span(600),steps=[dict(name='Flow A (example)',seconds=None),dict(name='Flow B (example)',seconds=None)]),'warmup')
med=item('meditation','meditation',dict(name='TEST · Meditation',duration_seconds=span(300),method='Illustrative breathing awareness'),'cooldown')
example['training']={'anchor_date':str(start),'cycle_length':3,'days':[{'sessions':[session('Morning run','07:00',[run]),session('Afternoon mixed','16:00',[yoga,strength,interval,med])]},{'sessions':[session('Recovery',None,[copy.deepcopy(yoga),copy.deepcopy(med)])]},{'sessions':[]}]}
food=copy.deepcopy(json.loads((root/'sample_plan.json').read_text())['diet']['food_definitions'][0]);food['id']=uid('food');food['name']='TEST ONLY · Egg';food['source']='Synthetic acceptance-test reference, not a dietary recommendation'
unknown=copy.deepcopy(food);unknown.update(id=uid('unknown food'),name='TEST ONLY · Unknown nutrition',state='readyToEat');unknown['nutrition']={k:None for k in unknown['nutrition']}
def ingredient(name,f,qty):return dict(id=uid(name),food=copy.deepcopy(f),quantity=None if qty is None else dict(milli=qty,unit='piece'),source='external',batch_ids=[])
days=[]
for i in range(7):
 breakfast=dict(slot_id='breakfast',title='TEST · Breakfast',time='08:30',items=[ingredient(f'breakfast{i}',food,1000 if i%2==0 else 2000)],alternatives=[],selected_alternative_id=None)
 lunch=dict(slot_id='lunch',title='TEST · Lunch',time='12:30',items=[ingredient(f'lunch{i}',unknown if i==1 else food,None if i==1 else 2000)],alternatives=[],selected_alternative_id=None)
 options=[dict(id=uid(f'dinner{i}a'),title='TEST · Option A',items=[ingredient(f'dinner{i}a-item',food,1000)]),dict(id=uid(f'dinner{i}b'),title='TEST · Option B',items=[ingredient(f'dinner{i}b-item',food,3000)])]
 dinner=dict(slot_id='dinner',title='TEST · Dinner',time='19:00',items=[],alternatives=options if i%2==0 else [],selected_alternative_id=options[0]['id'] if i%2==0 else None)
 days.append(dict(date=str(start+timedelta(days=i)),targets=dict(kcal=2000+i*100,protein=100+i,carbs=250,fat=60),meals=[breakfast,lunch,dinner]))
example['diet']=dict(food_definitions=[food,unknown],days=days)
(root/'prp_plan.v2.first_import.example.json').write_text(json.dumps(example,ensure_ascii=False,indent=2)+'\n')
