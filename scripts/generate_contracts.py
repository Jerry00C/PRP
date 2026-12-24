#!/usr/bin/env python3
"""Generate complete JSON Schemas and an explicitly labeled sample plan."""
from pathlib import Path
import json,uuid,datetime
root=Path(__file__).resolve().parents[1]/'Contracts';root.mkdir(exist_ok=True)
def obj(p,required=None):return {'type':'object','properties':p,'required':list(p) if required is None else required,'additionalProperties':False}
def arr(items,maxItems=20000,minItems=0):return {'type':'array','items':items,'minItems':minItems,'maxItems':maxItems}
def ref(s):return {'$ref':'#/$defs/'+s}
def integer(lo=0,hi=9223372036854775807):return {'type':'integer','minimum':lo,'maximum':hi}
def text(n=500):return {'type':'string','maxLength':n}
def nullable(x):return {'anyOf':[x,{'type':'null'}]}
date={'type':'string','format':'date','pattern':r'^\d{4}-\d{2}-\d{2}$'}
uid={'type':'string','format':'uuid'}
nutrition=obj({k:nullable({'type':'number','minimum':0,'maximum':100000}) for k in ['kcal','protein','carbs','fat']})
defs={'nutrition':nutrition,'mass':obj({'milligrams':integer(0,1000000000)}),'quantity':obj({'milli':integer(0,1000000000),'unit':{'enum':['g','ml','piece']}})}
defs['food']=obj({'id':uid,'name':text(100),'state':{'enum':['raw','cooked','readyToEat']},'basis':ref('quantity'),'nutrition':ref('nutrition'),'source':text(500),'estimated':{'type':'boolean'}})
defs['ingredient']=obj({'id':uid,'food':ref('food'),'quantity':ref('quantity'),'source':{'enum':['inventory','external']},'batch_ids':arr(uid,100)})
defs['target_set']=obj({'reps':integer(1,200),'weight':ref('mass'),'rest_seconds':integer(0,1800)})
defs['exercise']=obj({'id':uid,'name':text(100),'equipment':text(100),'load_basis':{'enum':['total','one_dumbbell','bodyweight','other']},'sets':arr(ref('target_set'),20,1)})
defs['cycle_day']=obj({'title':text(100),'summary':text(500),'minutes':integer(0,600),'exercises':arr(ref('exercise'),20)})
defs['training']=obj({'anchor_date':date,'cycle_length':integer(1,31),'days':arr(ref('cycle_day'),31,1)})
defs['meal_template']=obj({'slot_id':{'enum':['breakfast','lunch','pre_workout','post_workout']},'title':text(100),'time':{'type':'string','pattern':r'^([01][0-9]|2[0-3]):[0-5][0-9]$'},'items':arr(ref('ingredient'),30,1)})
header={'schema_version':{'const':1},'type':{},'exported_at':{'type':'string','format':'date-time'},'app_version':text(50)}
plan=obj(header|{'type':{'const':'prp_plan'},'plan_id':uid,'revision':integer(1,1000000),'base_revision':integer(0,999999),'effective_from':date,'effective_to':date,'timezone':text(100),'mode':{'const':'replace_future_window'},'units':obj({'training_weight':{'const':'mg'},'food_quantity':{'const':'milli'},'nutrients':{'const':'decimal'}}),'training':ref('training'),'diet':obj({'targets':ref('nutrition'),'food_definitions':arr(ref('food'),500),'meal_templates':arr(ref('meal_template'),4,4)})})
defs['actual_set']=obj({'id':uid,'index':integer(0,19),'target':ref('target_set'),'weight':ref('mass'),'reps':integer(0,200),'completed':{'type':'boolean'}},['id','index','target','completed'])
defs['session_exercise']=obj({'id':uid,'prescription':ref('exercise'),'sets':arr(ref('actual_set'),20)})
defs['session']=obj({'id':uid,'scheduled_id':uid,'date':date,'title':text(100),'status':{'enum':['active','suspended','finished']},'index':integer(0,19),'elapsed_ms':integer(),'running_since':integer(),'rest_until':integer(),'exercises':arr(ref('session_exercise'),20)},['id','scheduled_id','date','title','status','index','elapsed_ms','exercises'])
defs['daily_meal']=obj({'id':uid,'date':date,'slot_id':text(50),'title':text(100),'time':text(20),'draft_revision':integer(1),'user_edited':{'type':'boolean'},'draft':arr(ref('ingredient'),30),'intake_revision':integer(1),'actual':arr(ref('ingredient'),30)},['id','date','slot_id','title','time','draft_revision','user_edited','draft'])
defs['body_entry']=obj({'date':date,'weight':ref('mass'),'timezone':text(100)})
defs['batch']=obj({'id':uid,'food':ref('food'),'yield':ref('quantity'),'remaining':integer(),'expiry':date,'storage':text(500)},['id','food','yield','remaining','storage'])
defs['report_day']=obj({'date':date,'training':arr(ref('session')),'meals':arr(ref('daily_meal')),'weight':ref('body_entry'),'mood':{'enum':['calm','bright','energy','low','quiet']},'actual_nutrition':ref('nutrition'),'nutrition_target':ref('nutrition'),'coverage':obj({k:{'enum':['recorded','not_recorded','excluded','partially_or_fully_logged']} for k in ['training','intake','weight','mood']})},['date','training','meals','coverage'])
report=obj(header|{'type':{'const':'prp_week_report'},'period':obj({'from':date,'to':date,'timezone':text(100)}),'context':text(100000),'plans':arr(text(2000000)),'days':arr(ref('report_day'),7,7),'inventory':arr(ref('batch')),'inventory_as_of':{'type':'string','format':'date-time'},'note':text(2000)},['schema_version','type','exported_at','app_version','period','plans','days','inventory','inventory_as_of','note'])
backup=obj(header|{'type':{'const':'prp_backup'},'database_version':integer(1),'checksum':{'type':'string','pattern':'^[0-9a-f]{64}$'},'tables':{'type':'object','additionalProperties':arr({'type':'object','additionalProperties':{'type':['string','integer','number','null']}},200000)}})
for name,schema in [('prp_plan',plan),('prp_week_report',report),('prp_backup',backup)]:
 schema={'$schema':'https://json-schema.org/draft/2020-12/schema','$id':'https://prp.local/contracts/'+name+'.schema.json','title':name,'$defs':defs}|schema
 (root/(name+'.schema.json')).write_text(json.dumps(schema,indent=2,ensure_ascii=False)+'\n')
food={'id':'00000000-0000-4000-8000-000000000001','name':'Egg · cooked','state':'cooked','basis':{'milli':1000,'unit':'piece'},'nutrition':{'kcal':72,'protein':6.3,'carbs':0.4,'fat':4.8},'source':'Illustrative fixture; confirm reference before real use','estimated':True}
exercise={'id':'00000000-0000-4000-8000-000000000002','name':'Bench press','equipment':'barbell','load_basis':'total','sets':[{'reps':10,'weight':{'milligrams':40000000},'rest_seconds':90}]*3}
start='2026-11-17'
sample={'schema_version':1,'type':'prp_plan','exported_at':'2026-11-17T00:00:00Z','app_version':'1.0','plan_id':'00000000-0000-4000-8000-000000000003','revision':1,'base_revision':0,'effective_from':start,'effective_to':'2026-11-23','timezone':'Asia/Shanghai','mode':'replace_future_window','units':{'training_weight':'mg','food_quantity':'milli','nutrients':'decimal'},'training':{'anchor_date':start,'cycle_length':2,'days':[{'title':'Training','summary':'Illustrative plan — customize before use','minutes':45,'exercises':[exercise,exercise|{'id':'00000000-0000-4000-8000-000000000004','name':'Row'}]},{'title':'Rest','summary':'Rest day','minutes':0,'exercises':[]}]},'diet':{'targets':{'kcal':2400,'protein':180,'carbs':275,'fat':65},'food_definitions':[food],'meal_templates':[{'slot_id':slot,'title':title,'time':time,'items':[{'id':str(uuid.uuid5(uuid.NAMESPACE_URL,'prp-fixture-'+slot)),'food':food,'quantity':{'milli':2000,'unit':'piece'},'source':'external','batch_ids':[]}]} for slot,title,time in [('breakfast','Breakfast','08:00'),('lunch','Lunch','12:30'),('pre_workout','Pre-workout','16:30'),('post_workout','Post-workout','19:30')]]}}
(root/'sample_plan.json').write_text(json.dumps(sample,indent=2,ensure_ascii=False)+'\n')
