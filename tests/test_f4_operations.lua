local core=require 'pa26_core'
local model=require 'pa26_bindings'
local fixture=require 'support.fixture'
local vehicle=require 'pa26_vehicle'
local geometry=require 'pa26_geometry'
local prefs=require 'pa26_patrol_settings'

local lib=model.defaults(core.defaults())
lib.alerts.on_duty=true;lib.alerts.enabled=true
lib.vehicle.require_patrol=true;lib.vehicle.megaphone_require_patrol=true
lib.profile.name='Иван Петров';lib.profile.rank='Сержант';lib.profile.department='EPD';lib.profile.callsign='1-L-9'
lib.settings.help.visible=true;lib.settings.help.welcome=false
local function game()
 local s=fixture({demo=false,library=model.copy(lib),alerts=true,notifications=true,copilot=true,categoryWheel=true,productionWindows=true})
 s.vehicle=true
 getAllVehicles=function()check(not s.rendererContext);return{20,51}end
 doesVehicleExist=function(h)return h==20 or h==51 end
 sampGetVehicleIdByCarHandle=function(h)return true,h==20 and 105 or 106 end
 sampGetCarHandleBySampVehicleId=function(id)return true,id==105 and 20 or 51 end
 getCarModel=function(h)return h==20 and 426 or 597 end
 getNameOfVehicleModel=function()return'PREMIER'end
 getGxtText=function(key)return key=='PREMIER'and'Premier'or'Doherty'end
 getDriverOfCar=function(h)return h==20 and(s.exited and 0 or 99)or PLAYER_PED end
 getNumberOfPassengers=function()return 0 end
 getCarCoordinates=function(h)return 0,h==20 and 5 or 0,0 end
 getCarColours=function()return 999,999 end
 isCarOnScreen=function()return true end
 isLineOfSightClear=function()check(not s.rendererContext);return true end
 s.step()
 if s.frames[1].condition()then s.commands.pa26();s.step()end
 return s
end
local function click(s,label)
 s.click=label;s.render();eq(s.click,nil,label)
 check(not s.hasLog('Ошибка интерфейса'),table.concat(s.logs,'\n'))
end
local function hold(s,key,modifier)
 s.physicalDown=modifier and{[modifier]=true,[key]=true}or{[key]=true};s.step()
 s.physicalDown={};s.step()
end
local function run(s)
 for _=1,9 do s.step(1600)end
 check(not s.patrolSession.data.active)
end
for _,entry in ipairs({'f4','wheel','hotkey','hud'})do
 local s=game();local studio=s.workspace.studio
 if entry=='f4' then
  hold(s,0x73);click(s,'Начать 10-55##copilot-stop_order');s.step()
 elseif entry=='wheel'then
  check(s.runtime.env.wheelNavigate({kind='assist',id='assist-traffic-nearest',category='service'}));s.step()
 elseif entry=='hotkey' then
  hold(s,0x37,0x12)
 else
  s.workspace.library.vehicle.copilot.always_show_on_duty=true
  s.physicalDown={[0x12]=true};s.step()
  local c=s.copilot
  check(c.state.inVehicle and c.state.mouseAllowed)
  check(not s.vehicleController.selected,'Start from the idle HUD without a selected vehicle')
  local bounds,metrics=assert(c.bounds),assert(c.hudMetrics)
  eq(metrics.buttons[1][1],'stop_order')
  local scale=metrics.scale
  s.mx=bounds.x+12*scale+(metrics.wrap-4*scale)/4
  s.my=bounds.y+metrics.titleH+metrics.bodyH+38*scale
  s.mouseClicks={[0]=true};s.step();s.mouseClicks=nil
  eq(assert(c.widgetMail).action,'stop_order')
  eq(#s.sent,0,'Rendering a HUD click only posts to the main loop')
  s.physicalDown={}
  for _=1,5 do
   s.step(50)
   if studio.vehicleConfirm or c.offers[1] then break end
  end
  eq(c.widgetMail,nil,'The main loop consumes the HUD action')
 end
 local p=assert(studio.vehicleConfirm or s.copilot.offers[1],entry)
 eq(p.action,'stop_order');eq(p.driver.id,37);eq(p.description,'Premier');eq(#s.sent,0)
 local preview=table.concat(p.prepared.lines,'\n')
 check(preview:find('Сержант EPD Петров',1,true));check(not preview:find('неизвест',1,true))
 if studio.vehicleConfirm then click(s,'ДА##confirm-yes')
 else s.copilot:shown(p.token);check(s.copilot:decide(p.token,true))end
 run(s)
 eq(s.copilot.phase,'10-55');eq(s.vehicleController.phase,s.copilot.phase);eq(s.copilot.stopWarnings,1)
 eq(#s.sent,#p.prepared.lines)
 if entry=='hud'then
  for _,button in ipairs(assert(s.copilot.hudMetrics).buttons)do check(button[1]~='stop_order')end
 end
 for _,row in ipairs(s.sent)do check(row.line:match('^/m '))end
 onScriptTerminate(s.script)
end

-- Start VICTOR directly from F4 and use the existing report timer without starting patrol.
do
 local s=game();local studio=s.workspace.studio
 s.workspace.library.patrol_session.enabled=true
 s.workspace.library.vehicle.pursuit_interval_ms=5000
 s.workspace.library.vehicle.pursuit_confirmation=true
 s.workspace.library.radio_guard.lead_ms=1000
 hold(s,0x73);click(s,'10-57 · Начать погоню##copilot-pursuit');s.step()
 local p=assert(studio.vehicleConfirm);eq(p.action,'pursuit');eq(#s.sent,0)
 click(s,'ДА##confirm-yes');s.step()
 hold(s,0x73);run(s)
 eq(s.copilot.phase,'Преследование');check(s.patrol.active)
 eq(s.patrol:view().label,'Погоня 10-57');eq(#s.sent,#p.prepared.lines)
 local ticket=s.radioGuard:first();check(ticket and ticket.phase=='confirm' and ticket.spec.pursuitKey)
 check(s.radioGuard:decide(ticket.token,true))
 for _=1,3 do s.step(1200)end
 check(#s.sent>#p.prepared.lines);check(s.sent[#p.prepared.lines+1].line:find('продолжаю преследование',1,true))
 s.events.onVehicleStreamOut(105);s.step()
 check(not s.patrol.active);check(not s.patrolSession.data.active)
 onScriptTerminate(s.script)
end

-- Exercise real start/end reports through the shared executor while the
-- independent VICTOR occurrence is counting down or waiting for Y/N.
do
 local function untilReady(s,predicate,name)
  for _=1,36 do
   local result=predicate()
   if result then return result end
   s.step(500)
  end
  return assert(predicate(),name)
 end
 local function patrolAction(s,action)
  local p,why=s.patrolSession:propose(action);check(p,why)
  check(#p.prepared.lines>1,'Use a multi-line patrol report to exercise the shared busy queue')
  check(s.patrolSession:accept(p));s.step()
  check(s.patrolSession.awaitingReport,'Session radio report is still in flight')
 end
 local function patrolSettled(s,active)
  untilReady(s,function()return not s.patrolSession.awaitingReport and
    (s.patrolSession.data.active~=nil)==active and not s.workspace.executor.queue end,'Patrol transition completed')
  s.step()
 end
 local function confirmPursuit(s)
  return untilReady(s,function()
   local ticket=s.radioGuard.tickets[s.patrol.currentKey]
   return ticket and ticket.phase=='confirm'and ticket
  end,'Pursuit confirmation')
 end
 local function reports(s)
  local count=0
  for _,row in ipairs(s.sent)do if row.line:find('продолжаю преследование',1,true)then count=count+1 end end
  return count
 end
 for _,changed in ipairs({false,true})do
  local s=game()
  local patrolConfig=s.workspace.library.patrol_session
  patrolConfig.enabled=true;patrolConfig.mode='police';patrolConfig.post='Сектор патруля'
  patrolConfig.unit=changed and'2-L-10'or'1-L-9'
  patrolConfig.start_template=string.rep('Начинаю движение по району. ',6)
  patrolConfig.finish_template=string.rep('Патруль завершён, возвращаюсь. ',6)
  s.workspace.library.alerts.patrol.post='Резервный сектор'
  local vehicleConfig=s.workspace.library.vehicle
  vehicleConfig.pursuit_interval_ms=14000;vehicleConfig.pursuit_confirmation=true
  vehicleConfig.pursuit_periodic_template='{unit}, продолжаю преследование 10-57 VICTOR.'..(changed and' {post}.'or'')
  s.workspace.library.radio_guard.lead_ms=1000
  s.step();patrolAction(s,'start');patrolSettled(s,true)
  check(s.vehicleController:selectNearest());s.step()
  local p,err=s.copilot:propose('pursuit');check(p,err);check(s.copilot:accept(p))
  untilReady(s,function()return s.copilot.phase=='Преследование'and s.patrol.active and not s.workspace.executor.queue end,'VICTOR started')
  s.step()
  local cycle=s.patrol.cycle
  local key=s.patrol.env.settings().pursuitKey;check(key)
  if not changed then
   s.step(1000)
   local before=s.patrol.remaining
   patrolAction(s,'finish');patrolSettled(s,false)
   eq(s.patrol.cycle,cycle,'Finishing patrol keeps the pursuit occurrence');eq(s.patrol.env.settings().pursuitKey,key)
   check(s.patrol.remaining>0 and s.patrol.remaining<before,'Countdown continues after the end report')
   before=s.patrol.remaining
   patrolConfig.mode='prison';patrolConfig.post='Другой пост'
   patrolAction(s,'start');patrolSettled(s,true)
   eq(s.patrol.cycle,cycle);eq(s.patrol.env.settings().pursuitKey,key)
   check(s.patrol.remaining>0 and s.patrol.remaining<before,'Starting a prison patrol keeps the same VICTOR clock')
  end
  local ticket=confirmPursuit(s)
  local token,preview=ticket.token,table.concat(ticket.plan.lines,'\n')
  eq(s.patrol.remaining,0);eq(reports(s),0)
  -- The active call sign is on the patrol record. This changes the fallback
  -- for a later independent report without editing that record.
  if changed then patrolConfig.unit='1-L-9'end
  patrolAction(s,'finish');patrolSettled(s,false)
  ticket=confirmPursuit(s)
  eq(s.patrol.cycle,cycle);eq(s.patrol.env.settings().pursuitKey,key)
  eq(ticket.token,token);eq(s.patrol.remaining,0);eq(reports(s),0)
  if changed then
   check(preview:find('2-L-10',1,true) and preview:find('Сектор патруля',1,true))
   local currentUnit=s.radioGuard.state.unit
   local updated=table.concat(ticket.plan.lines,'\n')
   check(currentUnit and currentUnit~='2-L-10')
   check(updated:find(currentUnit,1,true) and updated:find('Резервный сектор',1,true),updated)
   check(ticket.acceptedPlan==nil,'Changed report text needs new consent')
  else eq(table.concat(ticket.plan.lines,'\n'),preview)end
  s.radioGuard:shown(token);check(s.radioGuard:decide(token,true))
  untilReady(s,function()return reports(s)==1 end,'Confirmed pursuit report sent')
  for _=1,4 do s.step(500)end
  eq(reports(s),1,'No duplicate report across patrol changes')
  s.vehicleController:clearTarget('Тест потери машины');s.step()
  check(not s.patrol.active)
  onScriptTerminate(s.script)
 end
end

-- HUD actions use the same action router and locked target as the F4 controls.
local s=game();local studio=s.workspace.studio
hold(s,0x37,0x12)
local stop=s.copilot.offers[1];s.copilot:shown(stop.token);check(s.copilot:decide(stop.token,true));run(s)
local function hud(action)
 s.copilot.widgetMail={action=action,life=s.copilot.life,at=s.copilot.now};s.step();s.step()
end
hud('megaphone_order')
local order=studio.vehicleConfirm or s.copilot.offers[1];check(order and order.action=='megaphone_order');eq(order.driver.id,37)
if studio.vehicleConfirm then click(s,'ДА##confirm-yes')
else s.copilot:shown(order.token);check(s.copilot:decide(order.token,true))end
run(s);eq(s.copilot.stopWarnings,2)
hud('pursuit')
check(studio.vehicleConfirm and studio.vehicleConfirm.action=='pursuit')
eq(studio.vehicleConfirm.reportValues.unit,'1-L-9')
click(s,'ДА##confirm-yes');run(s)
eq(s.copilot.phase,'Преследование')
local before=#s.sent
hud('pursuit_wanted');run(s)
eq(studio.wantedRouteChoice,nil,'The pursuit action goes straight to the PA form')
check(studio.caseForm and studio.caseForm.kind=='wanted');eq(studio.caseForm.target.id,37)
check(not studio.caseForm.reason_id or studio.caseForm.reason_id=='')
eq(#s.sent,before,'Opening the standard reason form does not send anything')
hold(s,0x79)
if studio.caseForm and s.frames[4].condition()then hold(s,0x73)end
-- The standalone controller has no implicit charge in the pursuit preview.
local mark=assert(s.copilot:propose('pursuit_mark'))
eq(mark.prepared.lines[1],'/pt 37');eq(#mark.prepared.lines,1)
for _,row in ipairs(s.sent)do check(not row.line:match('^/su ')and not row.line:match('^/pt '))end
onScriptTerminate(s.script)

-- Probe passive overlay via the real input callback. Outside ×, the game owns the click.
s=game();studio=s.workspace.studio
local name='Клавиши PA##pa26-help-overlay'
local panel=assert(s.windows[name])
check(table.concat(s.drawnText,'\n'):find('Alt+7 — Начать 10-55',1,true))
local helpKey={key=0x38,ctrl=true,alt=false,shift=true}
s.workspace.library.vehicle.select_shortcut=helpKey
s.drawnText={};s.step()
check(table.concat(s.drawnText,' '):find(model.shortcutName(helpKey)..' — Начать 10-55',1,true))
s.workspace.library.vehicle.select_shortcut={key=0,ctrl=false,alt=false,shift=false}
s.drawnText={};s.step();check(table.concat(s.drawnText,'\n'):find('Отключено — Начать 10-55',1,true))
local function clickAt(x,y)
 s.mx,s.my=x,y;local old=s.consumed
 onWindowMessage(0x201,0,0);onWindowMessage(0x202,0,0)
 return s.consumed-old
end
panel=assert(s.windows[name])
local cx,cy=panel.x+panel.width-12,panel.y+12
eq(clickAt(cx,cy),0,'No capture during normal gameplay')
s.physicalDown={[0x12]=true};s.step()
eq(clickAt(panel.x+10,panel.y+36),0,'Overlay body passes clicks through')
s.mx,s.my=panel.x+16,panel.y+13
local originalX,originalY=panel.x,panel.y
local beforeDrag=s.consumed
onWindowMessage(0x201,0,0)
eq(s.consumed-beforeDrag,1,'Alt and the title grab the panel')
s.mx,s.my=s.mx-135,s.my+55
s.step()
local moved=assert(s.windows[name])
check(moved.x<originalX and moved.y>originalY)
eq(s.workspace.library.settings.help.position,nil,'Dragging does not save every frame')
onWindowMessage(0x202,0,0)
eq(s.consumed-beforeDrag,2)
s.step(250)
local savedPosition=s.savedLibrary().settings.help.position
check(savedPosition and savedPosition.x<1 and savedPosition.y>0)
panel=assert(s.windows[name])
cx,cy=panel.x+panel.width-12,panel.y+12
s.chat=true;eq(clickAt(cx,cy),0,'Chat activation blocks close even before a new frame')
s.mx,s.my=panel.x+16,panel.y+13
eq(clickAt(s.mx,s.my),0,'Chat activation blocks a new drag')
s.chat=false;s.step()
eq(clickAt(cx,cy),2,'Only the X click pair is consumed')
s.step();check(not s.workspace.library.settings.help.visible);check(not s.savedLibrary().settings.help.visible)
s.physicalDown={};s.step();s.commands.pa26();s.page('settings')
click(s,'6. Экран, HUD и карта##settings-tab-general');studio.screenSettingsPage='hud'
s.toggle='Показывать подсказки клавиш##pa26-help-visible';s.render();eq(s.toggle,nil)
s.step(500);check(s.savedLibrary().settings.help.visible)
onScriptTerminate(s.script)

-- User-visible report values, migration, and punctuation.
local vc=require('pa26_vehicle_settings').defaults()
local car={id=2,model_id=426,model_name='Premier',color1=0,color2=0}
eq(assert(vehicle.describe(car,vc)).vehicle_description,'Чёрный Premier')
car.color2=999;eq(assert(vehicle.describe(car,vc)).vehicle_description,'Чёрный Premier')
car.color1=999;eq(assert(vehicle.describe(car,vc)).vehicle_description,'Premier')
eq(vehicle.colorTemplate('Транспорт {model}, цвет: {vehicle_color}, район {area}.',{vehicle_color=''}),'Транспорт {model}, район {area}.')
local old=prefs.defaults()
old.start_template='{local_tag}{unit}, начинаем патрулирование по городу {city}. Экипаж: {crew}. Район: {area}, квадрат {map_square}. Далее доступны.'
local cfg=assert(prefs.validate(old));check(cfg.start_template:find('{patrol_start}',1,true))
old.start_template='Личный текст: {patrol_start}.';eq(assert(prefs.validate(old)).start_template,old.start_template)
local preset=assert(io.open('presets/pa-settings.json','rb'))
local patrol=TEST_JSON_DECODE(preset:read('*a')).settings.data.patrol_session
preset:close()
check(assert(prefs.validate(patrol)).start_template:find('{patrol_start}',1,true))
local report=require 'pa26_report_context'
for _,case in ipairs({{nil,'начинаю патруль','1-L-1'},{false,'начинаю патруль','1-L-1'},{true,'начинаем патруль','1-A-1'}})do
 local people=case[1]~=nil and{{id=37,name='Person_Name',verifiedPolice=case[1],ic_name='Имя Напарника'}}or{}
 local v=report.values({inVehicle=true,colleagues={patrolCrew=people,patrolOccupants=2}},{name='Иван Петров',department='EPD'},{})
 eq(v.patrol_start,case[2]);eq(v.unit,case[3])
end
for _,d in ipairs({{1366,768},{1920,1080},{2560,1440}})do
 local w=geometry.rect(d[1],d[2],'assist')
 check(w.x>=16 and w.y>=16 and w.x+w.width<=d[1]-16 and w.y+w.height<=d[2]-16)
 local min=geometry.bounds(d[1],d[2],'assist')
 eq(min.minW,420);eq(min.minH,380)
end

-- Launcher-facing chat events cannot answer the window question. The actual notice routes Y into the next preview.
do
 local g=game();local c=g.copilot
 g.workspace.library.vehicle.copilot.stationary_offer=false
 hold(g,0x37,0x12)
 local start=assert(c.offers[1]);c:shown(start.token);check(c:decide(start.token,true));run(g)
 check(not c:propose('armed'),'No weapon report before RP while in the cruiser')
 g.vehicle=false;g.distance=2
 getCarCoordinates=function(h)return 0,h==20 and 3 or 0,0 end
 g.step(700)
 check(not c:propose('armed'),'Exiting and approaching do not trigger a weapon report')
 local function dispatch(action)
  local p,why=c:propose(action);check(p,why);check(c:accept(p))
  for _=1,12 do
   g.step(900)
   if c.done[action] then return end
  end
  error(action..' did not complete: '..table.concat(g.logs,' | '))
 end
 dispatch('approach');g.step()
 local armed
 for _,p in ipairs(c.offers)do if p.action=='armed'then armed=p end end
 check(armed and armed.label:find('Возможно вооружены',1,true))
 check(table.concat(armed.prepared.lines,' '):find('возможно, вооружены',1,true))
 check(g.notifications.active and g.notifications.active.token==armed.token)
 c:shown(armed.token);check(c:decide(armed.token,false))
 dispatch('window_question')
 local q=assert(c.windowAwait)
 g.events.onServerMessage(-1,codec.encode('Окно открыто. ( '..g.name..' )'))
 local sent=#g.sent
 local age=assert(core.elapsed(c.now,q.at))
 g.step(4999-age);check(not c:windowCandidate());check(not c.windowReply)
 g.step(1)
 local notice=assert(g.notifications.active)
 eq(notice.token,q.token);eq(notice.title,'Игрок сказал, что окно открыто?')
 check(g.notifications.buttons.yes and g.notifications.buttons.no)
 g.step(150);hold(g,0x59)
 eq(c.windowReply,'open');eq(#g.sent,sent,'The window answer only presents the greeting')
 check(not c.incident.introduced)
 dispatch('greet_stop');eq(g.sent[#g.sent].line,'/ud 37')
 check(c.incident.introduced)
 for _,offer in ipairs(c.offers)do check(offer.action~='finish')end
 onScriptTerminate(g.script)
end

-- The F4 report uses the same preview and executor with its independent radio channel.
do
 local g=game();local ws=g.workspace.studio
 g.workspace.library.vehicle.copilot.swat_channel='/f'
 hold(g,0x73);ws.assistPage='patrol';ws.assistPatrolPage='reports';g.render()
 click(g,'SWAT · Обстановка спокойная##copilot-quick-swat_patrol')
 local p=assert(ws.vehicleConfirm);eq(p.action,'swat_patrol');eq(#g.sent,0)
 local reportText=table.concat(p.prepared.lines,' ')
 check(reportText:find('/f ',1,true));check(reportText:find('Обстановка спокойная.',1,true))
 click(g,'ДА##confirm-yes');run(g)
 eq(#g.sent,#p.prepared.lines);check(not g.copilot.phase)
 onScriptTerminate(g.script)
end
