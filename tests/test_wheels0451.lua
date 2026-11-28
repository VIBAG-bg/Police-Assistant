local m=require 'pa26_bindings';local core=require 'pa26_core';local author=require 'pa26_author_presets';local wheel=require 'pa26_wheel'
local function read(p)local f=assert(io.open(p,'rb'));local s=f:read('*a');f:close();return TEST_JSON_DECODE(s)end
local o=read('docs/qa/0.45.1/AUTHOR_ORACLE.json').expected;local cfg=core.defaults();local lib=m.defaults(cfg)
o.car.frisk={23,24,28,25,26,27,31,30,45,56}
table.insert(o.car_order.root,3,'frisk')
local movedFoot={['assist-megaphone']='detention',['copilot-finish']='service'}
lib.bindings={};lib.next_id=1;lib.wheel={0,0,0,0,0,0};lib.settings.wheel_car_classic={0,0,0,0,0,0}
lib=assert(author.prepare('binds',read('presets/pa-binds.json'),lib,cfg)).library
lib=assert(author.prepare('settings',read('presets/pa-settings.json'),lib,cfg)).library
for _,inVehicle in ipairs({false,true})do
 local built=wheel.build(lib,0,true,{inVehicle=inVehicle})
 check(not built.bySystem['procedure-wanted_list'])
 local found=0
 for _,cat in ipairs(built.categories)do for _,entry in ipairs(cat.items)do
  if entry.binding and entry.binding.author_ref=='A03' then
   found=found+1;eq(entry.id,3);check(entry.binding.script:find('\n/wanted',1,true))
  end
 end end
 eq(found,1,'Exactly one author action opens /wanted in each wheel')
 local explicit=m.copy(lib)
 explicit.settings[inVehicle and 'wheel_car_system_groups' or 'wheel_system_groups']['procedure-wanted_list']='wanted'
 check(wheel.build(explicit,0,true,{inVehicle=inVehicle}).bySystem['procedure-wanted_list'])
end
lib.alerts.on_duty=true;lib.alerts.enabled=true;lib.vehicle.enabled=true;lib.vehicle.copilot.enabled=true
lib.procedures.wanted_wheel=true;lib.procedures.wanted_enabled=true;lib.procedures.wanted_assistant_enabled=true
for _,car in ipairs({false,true})do
 local state={inVehicle=car,onDuty=true,copilot={car={id=1},phase='10-55'}}
 local catalog=wheel.build(lib,1,true,state);eq(#catalog.categories,car and 7 or 8)
 eq(catalog.bySystem['pa-gps-clear'],nil)
 local expected=car and o.car or o.foot;local root=car and o.car_order.root or o.foot_order.root
 for i,g in ipairs(root)do eq(catalog.categories[i].id,g)
  local actual={}
  for _,item in ipairs(catalog.byCategory[g].items)do
   if car or not movedFoot[item.id]then actual[#actual+1]=item.id else eq(g,movedFoot[item.id])end
  end
  local activeExpected={}
  for _,id in ipairs(expected[g])do
   if id~='pa-gps-clear' and id~='procedure-wanted_list' and (car or not movedFoot[id])and
       not(car and (g=='custom'and id==53 or g=='service'and id==56))then activeExpected[#activeExpected+1]=id end
  end
  for n,id in ipairs(activeExpected)do eq(actual[n],id,(car and'car'or'foot')..' '..g..' '..n..': '..tostring(actual[n]))end
 end
 if car then
  eq(catalog.byId[20],nil)
  eq(catalog.byCategory.frisk.name,'Саспект');eq(#catalog.byCategory.frisk.items,10)
  eq(catalog.bySystem.shots.category,'custom');eq(catalog.bySystem.code0.category,'custom')
  check(wheel.available(catalog,{kind='binding',id=53,category='detention'},false,{id=37,ped=3,name='Target'}))
  check(not wheel.available(catalog,{kind='binding',id=53,category='custom'},false,{id=37,ped=3,name='Target'}))
 else
  for id,group in pairs(movedFoot)do eq(catalog.bySystem[id].category,group)end
  eq(#catalog.byCategory.custom.items,1);eq(catalog.byCategory.custom.items[1].id,88)
  for _,id in ipairs({46,47,48,49,68,69,70,71,72,74,75})do eq(catalog.byId[id],nil)end
 end
end
-- Every stock sector fits, including extra patrol and pursuit controls.
for _,car in ipairs({false,true})do
 for _,phase in ipairs({'none','10-55','10-57','10-66'})do
  for _,active in ipairs({false,true})do
   local state={inVehicle=car,onDuty=true,health=100,
    copilot=phase~='none'and{car={id=1},phase=phase,pinned='fast_wanted'}or nil,
    patrolSession=active and{active={status='active'}}or nil}
   local catalog=wheel.build(lib,1,true,state)
   eq(#catalog.categories,car and 7 or 8)
   for _,cat in ipairs(catalog.categories)do
    eq(cat.child_limit,car and 15 or 16)
    check(#cat.items<=cat.child_limit,cat.id..' '..phase..' '..tostring(#cat.items))
    local entries=wheel.entries(cat)
    check(entries[#entries].kind~='more',cat.id)
    if #cat.items>0 then eq(#entries,#cat.items)end
   end
  end
 end
end
local b=m.newBinding(100);b.wheel_visible=true;b.quick=true;lib.bindings[#lib.bindings+1]=b;lib.next_id=101
local c=wheel.build(lib,1,true,{inVehicle=false,onDuty=true})
eq(#c.byCategory.custom.items,2);eq(c.byCategory.custom.items[2].id,100)
lib.settings.wheel_names.citizen='Personal name';lib.settings.wheel_order.root={'custom','citizen'}
local kept=assert(m.validate(lib,cfg));eq(kept.settings.wheel_names.citizen,'Personal name');eq(kept.settings.wheel_order.root[1],'custom')
