-- Pure tactical state machine. Native observation lives in main/world modules.
-- Suggestions never send; each accepted frozen plan uses the ordinary executor.
local core=require 'pa26_core';local model=require 'pa26_bindings';local radio=require 'pa26_radio_text'
local settings=require 'pa26_copilot_settings';local vehicleModel=require 'pa26_vehicle'
local dispatch=require 'pa26_dispatch'
local M={};local C={};C.__index=C
M.actions={{'stop_order','10-55 · Мегафон: остановиться у обочины'}, {'stop','10-55 · Доклад об остановке'},
 {'approach','10-55 · Подойти к фаре и осмотреть салон'}, {'high_risk','10-66 · CODE 3 и запрос экипажей'},
 {'risk_order','10-66 · Выбросить ключи и выйти'}, {'pursuit','10-57 VICTOR · Начать погоню'},
 {'foot','10-57 FOXTROT · Пешая погоня'}, {'finish','Завершить ситуацию'}}
M.actions[#M.actions+1]={'explain_stop','10-55 · Назвать причину остановки'}
M.actions[#M.actions+1]={'explain_detention','Задержание · Основание и права'}
M.quick={{'call911','Вызов 9-1-1 · Код 3'},{'arrived','Прибыл на место · опрос граждан'},{'break_report','Перерыв · Код 7, до 15 минут'},{'lost','Потерян · Код 4 АДАМ'}}
M.quick[#M.quick+1]={'patrol_continue','Продолжаю патрулирование · Код 4'}
M.quick[#M.quick+1]={'busy_report','Временно занят · 10-8'}
M.dispatchActions=dispatch.actions
local carFree={call911=true,arrived=true,break_report=true,lost=true,patrol_continue=true,finish=true,explain_stop=true,documents=true,explain_detention=true}
for _,row in ipairs(dispatch.actions)do carFree[row[1]]=true end
carFree.fast_pt=true
carFree.busy_report=true
local swatActions={}
for _,row in ipairs(settings.swatReports)do swatActions[row[1]]=true;carFree[row[1]]=true end
local windowActions={window_question=true,window_knock=true}
local contactActions={window_question=true,window_knock=true,greet_stop=true,documents=true,explain_stop=true}
 local labels={stop_order='Машина выбрана · Предложить остановиться?',tire='Погоня продолжается · Предупредить об огне по колёсам?',stop='Машина остановилась · Доложить о 10-55?',return_car='Водитель вышел · Потребовать вернуться?',
 pursuit='Машина уезжает · Начать 10-57 VICTOR?',foot='Водитель убегает · 10-57 FOXTROT?',
 approach='Вы подошли к машине · Осмотреть салон?',high_risk='Машина остановилась после погони · 10-66?',
 armed='Возможно вооружены · Запросить поддержку?',combat='Попадание по офицеру · Передать CODE 0?',
 taser_warning='Пешая погоня · Предупредить о тайзере?',pursuit_mark='Повторить только /pt · без розыска?',fast_wanted='Ориентировка и розыск 8.1 · отдельно от /pt?',combat_wanted='Подтверждённое нападение · Розыск 2.2 · отдельно от /pt?'}
 for _,row in ipairs(M.quick)do labels[row[1]]=row[2]end
 for _,row in ipairs(dispatch.actions)do labels[row[1]]=row[2]end
 for _,row in ipairs(settings.swatReports)do labels[row[1]]=row[2]end
 labels.greet_stop='Представиться и показать жетон (/ud)?'
 labels.explain_stop='Назвать причину остановки?';labels.documents='Попросить паспорт и лицензии?';labels.explain_detention='Назвать основание задержания и разъяснить права?'
 local fast={fast_wanted=true,combat_wanted=true,pursuit_mark=true}
local orders={stop_order=true,megaphone_order=true}
local incidentAction={stop_order=true,megaphone_order=true,stop=true,pursuit=true,foot=true,finish=true,approach=true,
 high_risk=true,risk_order=true,return_car=true,tire=true,armed=true,taser_warning=true,pursuit_mark=true,
 fast_wanted=true,combat_wanted=true,window_question=true,window_knock=true,greet_stop=true,explain_stop=true,documents=true,explain_detention=true}
labels.megaphone_order='Передать требование остановиться через мегафон?'
local function safe(s)return s and s.session and s.alive and s.focused and not s.paused and not s.blocked and s.onDuty and s.radioEnabled end
local function idSame(a,b)return a and b and a.id==b.id and a.name==b.name and a.generation==b.generation end
local function coord(c)return c and core.finite(c.x)and core.finite(c.y)and core.finite(c.z)end
local function distance(a,b)if not coord(a)or not coord(b)then return end;return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)end
function M.expand(text,values)
 local why;text,why=require('pa26_report_context').directionTemplate(text,values);if not text then return nil,why end
 text=vehicleModel.colorTemplate(text,values)
 local missing,sparseIdentity
 local t=core.expandGender(text,values.gender):gsub('{([a-z_]+)}',function(k)
  local v=values[k];if v==nil then missing=k;return''end
  if v==''and(k=='rank'or k=='department'or k=='my_lastname')then sparseIdentity=true end
  return k=='local_tag'and(v~=''and tostring(v)..' 'or'')or tostring(v)
 end)
 if missing then return nil,'Недоступно поле: {'..missing..'}.'end
 if sparseIdentity then t=t:gsub(' +([,.!?:;])','%1'):gsub(' +',' ')end
 if t:find('[{}]')then return nil,'Проверьте переменные в тексте Copilot.'end;return t
end
function M.new(env)
 return setmetatable({env=env,life=1,serial=0,offers={},offerChecks=setmetatable({},{__mode='k'}),dismissed={},done={},tireWarnings=0,phase=nil},C)
end
function C:rememberPartial(p)
 if p and fast[p.action]and p.suSent then
  self.done[p.action]=true;self.pinned=not p.ptSent and'pursuit_mark'or nil
 end
end
function C:cancel(reason)
 local q=self.queued;self:rememberPartial(q);self.queued=nil;self.intent=nil;self.offers={}
 if q and self.env.cancel then self.env.cancel(q.token,reason)end
 self.fastPtTarget=nil;self.fastPtLive=nil;self.fastPtLiveAt=nil
end
function C:reset(reason)
 self:cancel(reason);self.lastDispatch=nil;self.life=self.life+1;self.phase=nil;self.car=nil;self.driver=nil;self.driverLive=nil;self.motion=nil;self.stillAt=nil
 self.done={};self.dismissed={};self.pinned=nil;self.pendingTaser=false;self.hadDriver=false;self.tireWarnings=0;self.lastMegaphoneAt=nil;self.startedAt=nil;self.lastDamage=nil;self.attackConfirmed=false;self.enteredDangerInPursuit=false;self.lastArea=nil;self.wasDanger=false;self.ownMotion=nil;self.ownStillAt=nil;self.lastDriverPoint=nil
 self.stopWarnings=0;self.followupAt=nil;self.pursuitStarted=false;self.stopReportOffered=false;self.damageMail=nil;self.hiddenLife=nil;self.repeatPaused=false;self.repeatAt=nil;self.lastStopOrderAt=nil;self.lastDriverSeen=nil;self.targetStopped=nil;self.lastStopReason=nil;self.groundRequest=nil;self.groundHandoff=nil
 self.incident=nil;self.lastCar=nil;self.inspectedDriver=nil;self.windowAwait=nil;self.windowReply=nil;self.windowSkipped=nil
end
function C:groundNavigation(action)
 local target,stamp
 if action=='explain_detention'and self.env.target then target,stamp=self.env.target()end
 if not target and self.driverLive then target=model.copy(self.driverLive);stamp=nil end
 if not target and self.env.target then target,stamp=self.env.target()end
 if not target then return nil,'Сначала выберите водителя либо человека для задержания.'end
 if action=='explain_stop'and not self.car then return nil,'Сначала выберите машину остановки.'end
 local currentStop=action=='explain_stop'and self.phase=='10-55'
 if currentStop and not idSame(target,self:stopDriver(false))then return nil,'Подойдите к водителю текущей остановки.'end
 self.serial=self.serial+1
 return {navigation=true,token='ground:'..self.life..':'..self.serial,action=action,kind=action=='explain_stop'and'stop'or'detention',
  label=action=='explain_stop'and M.expand(self.env.settings().window_open_offer_text,self:values())or'Выбрать основание задержания?',
  life=self.life,at=self.now,session=self.state.session,ped=self.state.ped,demo=self.state.demo,
  cfg=model.copy(self.env.settings()),vehicleCfg=model.copy(self.env.vehicle.env.settings()),
  groundTarget=model.copy(target),groundStamp=stamp,groundCar=not stamp and model.copy(self.car)or nil,stopIncident=currentStop}
end
function C:groundContextValid(p,extended)
 local age=p and core.elapsed(self.now,p.at)
 if not p or p.life~=self.life or not safe(self.state)or p.session~=self.state.session or p.ped~=self.state.ped or p.demo~=self.state.demo or
  not age or age>(extended and 600000 or self.env.settings().toast_ms)or not self.env.equal(p.cfg,self.env.settings())or
  not self.env.equal(p.vehicleCfg,self.env.vehicle.env.settings())then return false end
 if p.groundCar and(not vehicleModel.same(p.groundCar,self.car)or self.car.stale)then return false end
 if p.stopIncident and not idSame(p.groundTarget,self:stopDriver(false))then return false end
 if p.groundStamp then return self.env.validTarget and self.env.validTarget(p.groundTarget,p.groundStamp)or false end
 return idSame(p.groundTarget,self.driverLive)or false
end
function C:proposeGround(request,cfg,ground,handoff)
 if not self:groundContextValid(request,true)then return nil,'Водитель, машина или сцена изменились. Выберите основание заново.'end
 return self:propose(request.action,{cfg=cfg,request=request,ground=ground,handoff=handoff})
end
function C:pursuing()
 return self.pursuitStarted and(self.phase=='Преследование'or self.phase=='10-57 FOXTROT')or false
end
function C:inPursuit()
 local cfg=self.env.settings();return cfg.enabled and cfg.pursuit_retention and self:pursuing()or false
end
function C:retentionFor(target)
 if not target or not self:inPursuit()or not idSame(target,self.driver)then return end
 local cfg=self.env.settings();return{distance=cfg.pursuit_retain_distance,grace=cfg.pursuit_retain_grace_ms}
end
function C:observeDriver(target)
 if not target then return end
 local live=self.env.driver(target.id)
 if live then
  if not idSame(target,live)then return end
  if self:inPursuit()and(not core.finite(live.distance)or live.distance>self.env.settings().pursuit_retain_distance)then return end
  self.lastDriverSeen=self.now;return live
 end
 if not self:inPursuit()or not self.env.driverAccount then return end
 local account=self.env.driverAccount(target.id);local age=self.lastDriverSeen and core.elapsed(self.now,self.lastDriverSeen)
 if not idSame(target,account)or account.incompatible or not age or age>self.env.settings().pursuit_retain_grace_ms then return end
 account=model.copy(account);account.stale=true;return account
end
function C:seatedDriver()
 local c,live=self.car,self.driverLive
 if c and not c.stale and live and not live.stale and idSame(self.driver,live) and
  c.driver_id==live.id and c.driver_ped==live.ped and (not c.driver_name or c.driver_name==live.name) then return live end
end
function C:canEscalateStop()
 local cfg=self.env.settings()
 local at=self.incident and self.incident.flightAt
 return self.phase=='10-55'and(self.stopWarnings or 0)>=cfg.stop_warning_count and
  at and(core.elapsed(self.now,at)or math.huge)<cfg.stop_ms and not self.targetStopped and self:seatedDriver()~=nil
end
function C:pursuitWantedTarget()
 if not safe(self.state)or not self:pursuing()or not self.driver then return nil,'Начните погоню за установленной целью.'end
 local live=self:observeDriver(self.driver)
 if not idSame(self.driver,live)then return nil,'Водитель погони больше не подтверждается.'end
 return model.copy(live)
end
function C:hideHud()self.hiddenLife=self.life;return true end
function C:pauseRepeats()
 self.repeatPaused=not self.repeatPaused
 local out={};for _,p in ipairs(self.offers)do if not p.repeatOffer then out[#out+1]=p end end;self.offers=out
 self.repeatAt=self.now;return true
end
function C:damage(id,weapon,at)
 if core.validId(id)and core.finite(weapon)and weapon>=22 and weapon<=38 then self.damageMail={id=id,weapon=weapon,at=at,session=self.state and self.state.session}end
end
function C:values(override)
 local s=self.state;if not s then return nil,'Дождитесь подключения к игре.'end
 local v,err=self.env.vehicle:values(s,self.car);if not v then return nil,err end
 local cfg=override or self.env.settings();local c=self.car or self.lastCar or{}
 local colleagues=s.colleagues or{};local profile=self.env.profile()or{}
 v.department=profile.department or''
 if not v.unit or v.unit==''then v.unit=profile.callsign~=''and profile.callsign or colleagues.autoCallsign or'1-L-1'end
 if not v.station or v.station==''then v.station=colleagues.station or'LSPS'end
 if not v.crew or v.crew==''then v.crew=profile.name~=''and profile.name or s.my_name or'Офицер'end
 v.local_tag=v.local_tag or'';v.area=v.area or v.location or'не определён';v.map_square=v.map_square or'не определён';v.direction=v.direction or'не определено';v.city=v.city or'не определён'
 v.stop_area=self.incident and self.incident.area~=''and self.incident.area or v.area
 v.stop_map_square=self.incident and self.incident.square~=''and self.incident.square or v.map_square
 local bulletin=self.env.bulletin and self.env.bulletin(self.now)
 for key,value in pairs(require('pa26_stolen_bulletin').values(bulletin))do v[key]=value end
 v.occupants=tostring(c.occupants or 0);v.occupants_text=({[0]='салон пуст',[1]='внутри один',[2]='внутри двое',[3]='внутри трое',[4]='внутри четверо'})[c.occupants or 0]or('внутри '..tostring(c.occupants)..' чел.')
 v.vehicle_plate=vehicleModel.plate(c,cfg)
 v.driver_id=self.driver and tostring(self.driver.id)or'';v.driver_name=self.driver and self.driver.name:gsub('_',' ')or'Водитель'
 v.tac=cfg.tac_channel;v.stop_outcome=cfg.stop_outcome;v.armed_text=(c.armed or cfg.pursuit_armed or self.driverLive and self.driverLive.armed)and' Подозреваемые вооружены!'or''
 v.my_firstname=(profile.name~=''and profile.name or s.my_name or s.my_nick or'Офицер'):gsub('_',' '):match('^%S+')or'Офицер'
 if not self.car then v.vehicle_description=cfg.lost_vehicle_fallback end
 v.dispatch_officers=dispatch.officers(s);v.robbery_min_officers=cfg.robbery_min_officers
 v.officers=dispatch.officers(s);v.min_officers=cfg.min_officers
 v.warnings=self.tireWarnings;v.warning_count=cfg.warning_count;v.ooc_warning_count=cfg.ooc_warning_count
 local grounds=require 'pa26_operational'
 local stop=grounds.ground('stop',cfg.stop_ground,cfg.stop_branch,cfg.stop_custom)
 local detention=grounds.ground('detention',cfg.detention_ground,nil,cfg.detention_custom)
 v.stop_ground=stop and stop.title or'причина не выбрана';v.detention_ground=detention and detention.title or'основание не выбрано'
 v.ground_article=stop and stop.article or'';v.rank=profile.rank~=''and profile.rank or self.state.rank or'офицер';v.my_name=profile.name~=''and profile.name or self.state.my_name or self.state.my_nick or'Офицер'
 v.ground_speech=cfg._ground_speech or require('pa26_ground_speech').text(cfg,cfg.stop_ground,v.gender)
 if not cfg._ground_speech then local speech,err=M.expand(v.ground_speech,v);if not speech then return nil,err end;v.ground_speech=speech end
 return require('pa26_report_context').apply(v,cfg._report_values)
end
function C:documentsNeedGround(cfg)
 local text=cfg.templates.documents
 if not(text:find('{stop_ground}',1,true)or text:find('{ground_article}',1,true)or text:find('{ground_speech}',1,true))then
  return false
 end
 return not require('pa26_operational').ground('stop',cfg.stop_ground,cfg.stop_branch,cfg.stop_custom)
end
function C:armedReportReady()
 local s,c,driver=self.state,self.car,self.driverLive
 local radius=self.env.vehicle.env.settings().approach_distance+2
 return self.env.settings().armed_offer and self.phase and s and not s.inVehicle and c and not c.stale and
  idSame(self.inspectedDriver,driver)and self.inspectedDriver.ped==driver.ped and not driver.stale and driver.armed==true and
  core.finite(c.distance)and c.distance<=radius and core.finite(driver.distance)and driver.distance<=radius
end
function C:prepare(action,override)
 action=dispatch.aliases[action]or action
 local cfg=override or self.env.settings();local values,why=self:values(cfg);if not values then return nil,why end
 local vehicleVariant
 if orders[action]or action=='risk_order'then
  vehicleVariant=require('pa26_rp_context').class({car=self.car})
  if vehicleVariant=='unknown'then vehicleVariant=cfg._vehicle_variant end
  if vehicleVariant~='car'and vehicleVariant~='bike'then return nil,'Класс транспорта не подтверждён. Выберите авто / мотоцикл с предпросмотром.'end
 end
 if override and override._ground_target then values.driver_id=tostring(override._ground_target.id);values.driver_name=override._ground_target.name:gsub('_',' ')end
 local lines,wires,steps={},{},{}
 local contactSteps={};local windowPrompt
 local progress=self.phase=='10-55'and self.incident or nil
 local rpSignature,textSignature
 local function add(channel,text)
  local body,err=M.expand(text,values);if not body then return nil,err end
  if channel==''and body:match('^%s*[/@]')then return nil,'Текст речи не должен начинаться с команды.'end
  local p
  if channel=='/me'or channel=='/do'or channel=='/try'or channel=='/todo'then p,err=require('pa26_rp_text').line(channel..' '..body,self.env.codec,self.state.rpText,self.state.my_nick)
  else p,err=radio.prepare(channel,body,self.env.codec,self.state.radioText,self.state.rpText,self.state.my_nick)end
  if not p then return nil,err end;rpSignature=rpSignature or p.rpSignature;textSignature=textSignature or p.textSignature
  for _,x in ipairs(p.steps)do steps[#steps+1]=model.copy(x)end
  for _,x in ipairs(p.lines)do lines[#lines+1]=x end;for _,x in ipairs(p.wires)do wires[#wires+1]=x end
  if #steps>64 then return nil,'План слишком длинный: сократите тексты.'end;return true
 end
 local function template(key,channel)
  if type(cfg.templates[key])~='string'then return nil,'Заполните текст Copilot: '..tostring(key)end
  local stage=0
  for line in(cfg.templates[key]..'\n'):gmatch('(.-)\n')do if line~=''then
   local checkpoint
   if action=='risk_order'then
    if stage>0 then steps[#steps+1]={kind='wait',ms=vehicleVariant=='bike'and cfg.risk_bike_stage_ms or cfg.risk_car_stage_ms}end;stage=stage+1
    local prompt,why=M.expand(cfg.templates.risk_stage_question,values);if not prompt then return nil,why end
    checkpoint={kind='confirm',prompt=prompt,preview={},timeout_ms=cfg.risk_confirm_ms};steps[#steps+1]=checkpoint
   end
   local first=#lines+1;local ok,err=add(channel,line);if not ok then return nil,err end
   if checkpoint then for i=first,#lines do checkpoint.preview[#checkpoint.preview+1]=lines[i]end end
  end end;return true
 end
 local function explicitRp(key)
  if type(cfg.templates[key])~='string'then return nil,'Заполните RP Copilot: '..tostring(key)end
  for line in(cfg.templates[key]..'\n'):gmatch('(.-)\n')do if line~=''then local cmd,body=line:match('^(/%l+)%s+(.+)$')
   if cmd~='/me'and cmd~='/do'and cmd~='/try'and cmd~='/todo'then return nil,'В RP допустимы только /me, /do, /try и /todo.'end
   local ok,err=add(cmd,body);if not ok then return nil,err end
  end end;return true
 end
 local function command(text)local w,err=core.encodeWire(text,self.env.codec);if not w then return nil,err end
  steps[#steps+1]={kind='message',text=text,wire=w};lines[#lines+1]=text;wires[#wires+1]=w;return true end
 local function introduction(useUd)
  local ok,err=true
  if not progress or not progress.greeted then
   ok,err=template('intro',cfg.ground_channel or'/s')
   if ok and progress then contactSteps[#steps]='greeted' end
  end
  if ok and(not progress or not progress.badge)then
   ok,err=template('badge','/me')
   if ok and progress then contactSteps[#steps]=useUd and'badge'or'introduced' end
  end
  if ok and useUd and(not progress or not progress.ud)then
   if values.driver_id==''then return nil,'Для /ud нужен установленный собеседник.'end
   ok,err=command('/ud '..values.driver_id)
   if ok and progress then contactSteps[#steps]='introduced' end
  end
  return ok,err
 end
 local channel=self.env.vehicle.env.settings().channel;local ok,err
 local dispatchAction=dispatch.byAction[action]
 if action=='fast_pt'then
  if not cfg.fast_pt_enabled or not require('pa26_fast_pt').valid(self.fastPtTarget,self.state,cfg.fast_pt_distance)then return nil,'Цель /pt недоступна в пределах 50 м.'end
  ok,err=command('/pt '..self.fastPtTarget.id)
 elseif dispatchAction then
  if not cfg.dispatch_enabled then return nil,'Включите «Вызовы и спецситуации» в настройках Copilot.'end
  if dispatchAction.mega then ok,err=template(dispatchAction.radio,self.env.vehicle.env.settings().megaphone_channel)
  else
   ok=true
   if cfg.dispatch_rp_enabled and not dispatchAction.radioOnly then ok,err=explicitRp(self.state.inVehicle and dispatchAction.rp or dispatchAction.foot)end
   if ok then ok,err=template(dispatchAction.radio,channel)end
  end
 elseif swatActions[action]then
  if not cfg.swat_reports then return nil,'Включите доклады SWAT в настройках Copilot.'end
  ok,err=template(action,cfg.swat_channel)
 elseif action=='greet_stop'then
  if not progress or not self:stopDriver(false)then return nil,'Подойдите к водителю текущей остановки.'end
  if progress.introduced or progress.documentsRequested or progress.reasonExplained or progress.badge and not cfg.stop_greeting_ud then
   return nil,'Представление уже пройдено. Выберите следующий шаг общения.'
  end
  ok,err=introduction(cfg.stop_greeting_ud)
 elseif action=='documents'and progress then
  if not self:stopDriver(false)then return nil,'Подойдите к водителю текущей остановки.'end
  if progress.documentsRequested then return nil,'Запрос документов уже передан.'end
  if self:documentsNeedGround(cfg)then return nil,'В вашем шаблоне запроса есть причина. Сначала выберите её в форме 10-55.'end
  ok,err=template('documents',cfg.ground_channel or'/s')
  if ok then contactSteps[#steps]='documentsRequested' end
 elseif action=='explain_stop'or action=='documents'or action=='explain_detention'then
  local kind=action=='explain_detention'and'detention'or'stop'
  local ground;ground,err=require('pa26_operational').ground(kind,cfg[kind..'_ground'],cfg[kind..'_branch'],cfg[kind..'_custom'])
  if not ground then return nil,err end
  values.ground_article=ground.article
  local stopProgress=action=='explain_stop'and progress or nil
  if not stopProgress then progress=nil end -- Other procedures keep their own introduction.
  ok=true
  if cfg.ground_intro and(not stopProgress or not(stopProgress.introduced or stopProgress.documentsRequested or stopProgress.reasonExplained))then
   ok,err=introduction(cfg.ground_ud)
  end
  if ok and action=='explain_stop'and cfg._ground_speech then
   if type(cfg._ground_speech)~='string'or #cfg._ground_speech>4096 or not cfg._ground_speech:match('%S')or cfg._ground_speech:match('^%s*[/@]')or cfg._ground_speech:find('[%c{}]')or not core.validUtf8(cfg._ground_speech)then return nil,'Проверьте готовую реплику водителю: одна фраза без команд и переменных.'end
   ok,err=add(cfg.ground_channel or'/s',cfg._ground_speech)
  elseif ok then ok,err=template(action,cfg.ground_channel or'/s')end
  if ok and stopProgress then contactSteps[#steps]='reasonExplained' end
  if ok and action=='explain_stop'and not(stopProgress and stopProgress.documentsRequested)then
   ok,err=template('documents',cfg.ground_channel or'/s')
   if ok and stopProgress then contactSteps[#steps]='documentsRequested' end
  end
  if ok and action=='explain_detention'and cfg.ground_miranda then ok,err=template('miranda',cfg.ground_channel or'/s');if ok then ok,err=template('rights_extra',cfg.ground_channel or'/s')end end
 elseif fast[action]then
  if self.done[action]then return nil,'Это действие розыска уже передано в этой ситуации. Для нового случая завершите текущую ситуацию.'end
  if not self.driverLive or not idSame(self.driverLive,self.driver)then return nil,'Водитель не установлен или его ID уже сменил владельца.'end
  if action=='combat_wanted'and not self.attackConfirmed then return nil,'Нет подтверждённого нападения этого водителя.'end
  if action=='fast_wanted'and not self.pursuitStarted then return nil,'Сначала подтвердите начало погони и основание неподчинения.'end
  if action=='pursuit_mark'then ok=true else
   ok,err=explicitRp(action=='combat_wanted'and'combat_rp'or'wanted_rp');if ok then ok,err=command('/su '..self.driver.id..(action=='combat_wanted'and' 2 2'or' 8 1'))end
  end
  if ok and action=='pursuit_mark'then ok,err=command('/pt '..self.driver.id)end
 elseif action=='armed'then
  if not self:armedReportReady()then return nil,'Доклад доступен рядом с текущим водителем после осмотра транспорта и наблюдения оружия.'end
  ok,err=template('armed',channel)
 elseif action=='taser_warning'then
  if not self.driverLive or not core.finite(self.driverLive.distance)or self.driverLive.distance>20 or self.driverLive.armed or cfg.pursuit_armed or self.state.taserCombatText or(self.lastDamage and(core.elapsed(self.now,self.lastDamage)or 0)<=cfg.combat_ms)or(self.env.taserActive and not self.env.taserActive(self.state))then return nil,'В перестрелке, против вооружённого или без активного тайзера предложение отключено.'end
  ok,err=template('taser_warning','/s')
 elseif windowActions[action]then
  if not self:stopDriver(true,cfg)then return nil,'Подойдите к окну текущего водителя.'end
  if self:stopContactStarted()then return nil,'Разговор с водителем уже начат.'end
  if action=='window_question'and self.windowAwait then return nil,'Вопрос уже задан. Отметьте ответ водителя.'end
  ok,err=template(action,action=='window_question'and'/do'or'/me')
  if ok then contactSteps[#steps]=action end
  if ok and action=='window_question'then
   windowPrompt,err=M.expand(cfg.window_answer_text,values)
   if not windowPrompt then return nil,err end
   if cfg.window_ooc_hint then ok,err=template('window_hint','/n')end
  end
 elseif action=='approach'then
  if self.state.inVehicle or not self.car or self.car.stale or not core.finite(self.car.distance)or self.car.distance>self.env.vehicle.env.settings().approach_distance then return nil,'Выйдите из машины и подойдите к выбранному автомобилю.'end
  local h=self.state.gameHour;local night=core.finite(h)and(h<6 or h>=21)and cfg.night_flashlight
  local class=require('pa26_vehicle_types').class(self.car.model_id)
  local enclosed=class=='car'or class=='van'or class=='truck'or class=='bus'
  local key=enclosed and(night and'approach_night'or'approach_day')or class=='bike'and(night and'approach_bike_night'or'approach_bike_day')or'approach_neutral'
  ok,err=template(key,'/me');if ok then ok,err=template(enclosed and'window'or class=='bike'and'inspect_bike'or'inspect_neutral','/do')end
  if ok and cfg.window_ooc_hint then ok,err=template(enclosed and'ooc_hint'or'hint_bike','/n')end
 elseif action=='risk_order'then
  ok,err=template(vehicleVariant=='car'and((self.car.occupants or 0)>=2 and'risk_multi'or'risk_single')or'risk_open','/m')
 elseif orders[action]or action=='return_car'or action=='tire'then
  if orders[action]then
   if not self:seatedDriver()then return nil,'Нужен видимый и подтверждённый водитель выбранной машины.'end
   if action=='stop_order'and self.phase and self.phase~='10-55'then return nil,'Сначала завершите текущую ситуацию.'end
   if self.phase=='10-55'and(self.stopWarnings or 0)>=cfg.stop_warning_count then return nil,'Лимит требований 10-55 достигнут. Проверьте движение цели и выберите следующий шаг.'end
   if self.lastStopOrderAt and(core.elapsed(self.now,self.lastStopOrderAt)or 0)<cfg.stop_warning_cooldown_ms then return nil,'Дождитесь интервала между требованиями остановиться.'end
  end
  if action=='tire'and self.lastMegaphoneAt and(core.elapsed(self.now,self.lastMegaphoneAt)or 0)<cfg.warning_cooldown_ms then return nil,'Дождитесь интервала между предупреждениями.'end
  local class=self.car and require('pa26_vehicle_types').class(self.car.model_id)
  local key=action=='return_car'and not(class=='car'or class=='van'or class=='truck'or class=='bus')and'return_open'or action
  local megaphoneChannel=cfg._megaphone_channel or self.env.vehicle.env.settings().megaphone_channel
  if orders[action]then key=vehicleVariant=='bike'and'stop_order_bike'or'stop_order' end
  ok,err=template(key,orders[action]and megaphoneChannel or action=='return_car'and not self.state.inVehicle and'/s'or'/m')
 else
  if not cfg.templates[action]then return nil,'Неизвестное действие Copilot.'end
  ok,err=template(action,channel)
  if ok and cfg.backup_mark and(action=='high_risk'or action=='combat')then ok,err=template(action=='combat'and'backup_combat'or'backup_risk','/mark')end
 end
 if not ok then return nil,err end
 return {lines=lines,wires=wires,steps=steps,rpSignature=rpSignature,textSignature=textSignature,contactSteps=contactSteps,windowPrompt=windowPrompt}
end
function C:previewTemplate(key,cfg,megaphoneChannel)
 local values,err=self:values(cfg);if not values then return nil,err end
 if key=='explain_detention'then local g=require('pa26_operational').ground('detention',cfg.detention_ground,nil,cfg.detention_custom);values.ground_article=g and g.article or'основание не выбрано'end
 local note=settings.promptKeys[key]
 local text=note and cfg[key]or cfg.templates[key];if not text then return nil,'Неизвестная реплика.'end
 local body;body,err=M.expand(text,values);if not body then return nil,err end
 if note then return body end
 local order=key=='stop_order'or key=='stop_order_bike'
 if order or swatActions[key]or key=='armed'then
  local vcfg=self.env.vehicle.env.settings()
  local channel=order and(megaphoneChannel or vcfg.megaphone_channel)or swatActions[key]and cfg.swat_channel or vcfg.channel
  local out={}
  for line in(body..'\n'):gmatch('(.-)\n')do
   if line:find('%S')then
    local p;p,err=radio.prepare(channel,line,self.env.codec,self.state.radioText,self.state.rpText,self.state.my_nick)
    if not p then return nil,err end
    for _,part in ipairs(p.lines)do out[#out+1]=part end
   end
  end
  return table.concat(out,'\n')
 end
 local channels={explain_stop='/s',documents='/s',explain_detention='/s',miranda='/s',rights_extra='/s',approach_day='/me',approach_night='/me',window='/do',ooc_hint='/n',risk_single='/m',risk_multi='/m',return_car=self.state.inVehicle and'/m'or'/s',stop_order='/m',tire='/m',taser_warning='/s',backup_risk='/mark',backup_combat='/mark'}
 channels.intro=cfg.ground_channel or'/s';channels.badge='/me';channels.window_question='/do';channels.window_hint='/n';channels.window_knock='/me'
 for _,k in ipairs({'explain_stop','documents','explain_detention','miranda','rights_extra'})do channels[k]=cfg.ground_channel or'/s'end
 local channel=channels[key]or key=='gas_order'and self.env.vehicle.env.settings().megaphone_channel or self.env.vehicle.env.settings().channel
 if dispatch.isRp(key)then return body end
 local out={};for line in(body..'\n'):gmatch('(.-)\n')do if line~=''then out[#out+1]=(channel==''and''or channel..' ')..line end end;return table.concat(out,'\n')
end
function C:propose(action,options)
 action=dispatch.aliases[action]or action
 local cfg=self.env.settings();local s=self.state;local v=self.env.vehicle
 if not cfg.enabled or not v.env.settings().enabled or not safe(s)then return nil,'Включите Copilot, транспорт, службу и рацию.'end
 local vcfg=v.env.settings();local dispatchAction=dispatch.byAction[action]
 local mega=orders[action]or action=='risk_order'or action=='tire'or action=='return_car'or dispatchAction and dispatchAction.mega
 if mega and not vcfg.megaphone_enabled then return nil,'Включите мегафон в настройках.'end
 local patrol=v.env.patrol and v.env.patrol();local manualReport=swatActions[action]or dispatchAction and not dispatchAction.mega or
  ({call911=true,arrived=true,break_report=true,busy_report=true,lost=true,patrol_continue=true,fast_pt=true})[action]
 -- Existing restrictions remain available for additional tools and standalone megaphone use.
 local standaloneOrder=action=='megaphone_order'and self.phase~='10-55'
 local needsPatrol=(standaloneOrder and vcfg.megaphone_require_patrol or
  not incidentAction[action]and not manualReport and(vcfg.require_patrol or mega and vcfg.megaphone_require_patrol))==true
 if needsPatrol and(not patrol or patrol.status~='active')then return nil,'Сначала начните патруль или измените условие доступа.'end
 if not carFree[action]and not self.car then return nil,'Сначала выберите видимую машину.'end
 if action=='finish'and not self.phase then return nil,'Нет активной остановки или погони.'end
 if action=='stop'and self.phase and self.phase~='10-55'then return nil,'Сначала завершите текущую ситуацию.'end
 if self.car and self.car.stale and not fast[action]and not carFree[action]then return nil,'Нужно свежее наблюдение машины. Сохранена только ситуация.'end
 if action=='pursuit'and not self:seatedDriver()then return nil,'Нужен видимый и подтверждённый водитель для 10-57 VICTOR.'end
 if self.intent or self.queued then return nil,'Дождитесь текущего действия.'end
 if (action=='explain_stop'or action=='explain_detention')and not options then return self:groundNavigation(action)end
 if (orders[action]or action=='risk_order')and require('pa26_rp_context').class({car=self.car})=='unknown'and not(options and options.variant_choice)then
  local variants={}
  for _,variant in ipairs({'car','bike'})do
   local override=model.copy(options and options.cfg or cfg);override._vehicle_variant=variant
   local p,why=self:propose(action,{cfg=override,variant_choice=true});if not p then return nil,why end
   variants[variant]=p
  end
  return{rpVariants=true,variants=variants,token='copilot-variant:'..self.life..':'..self.serial}
 end
 local contactDriver
 if self.phase=='10-55'and contactActions[action]then
  contactDriver=self:stopDriver(windowActions[action],cfg)
  local target=options and options.cfg and options.cfg._ground_target
  if not contactDriver or target and not idSame(target,contactDriver)then return nil,'Подойдите к водителю текущей остановки.'end
 end
 local prepared,err=self:prepare(action,options and options.cfg);if not prepared then return nil,err end
 local note=fast[action]and action~='pursuit_mark'and'Автомобильная ориентировка PA: проверьте водителя и IC-основание. /su 8 1 — неподчинение ПД/ФБР; /su 2 2 — вооружённое нападение на гос. сотрудника. Погоня сама по себе не доказывает состав нарушения. Условный номер из ID авто — ваша RP-конвенция. ДА передаст только показанную RP и /su; /pt предлагается отдельно. Вопросов о маске и паспорте в этом пути нет; личность и основание подтверждает офицер. Результат определяет сервер.'or nil
 local guardRisk=action=='dispatch_business'and cfg.robbery_guard and dispatch.officers(s)<cfg.robbery_min_officers or false
 if dispatchAction then
  local values=self:values();note,err=M.expand(dispatchAction.mega and cfg.gas_confirmation_note or cfg.dispatch_confirmation_note,values)
  if not note then return nil,err end
  if guardRisk then local warning;warning,err=M.expand(cfg.robbery_warning,values);if not warning then return nil,err end;note=warning..'\n\n'..note end
 end
 self.serial=self.serial+1
 local proposal={token='copilot:'..self.life..':'..self.serial,action=action,life=self.life,session=s.session,ped=s.ped,demo=s.demo,at=self.now,
  groundCfg=options and model.copy(options.cfg),groundContext=options and model.copy(options.request),groundData=options and model.copy(options.ground),handoff=options and options.handoff,
  copilot=true,carFree=carFree[action]==true,needsPatrol=needsPatrol,patrol_id=patrol and patrol.id,target=not carFree[action]and model.copy(self.car)or nil,cfg=model.copy(cfg),car=not carFree[action]and model.copy(self.car)or nil,driver=not carFree[action]and model.copy(self.driver)or nil,prepared=prepared,
  phase=self.phase,label=labels[action]or action,assault=action=='combat_wanted',description=(self:values()or{}).vehicle_description,
  confirmationNote=note,confirmationTitle=guardRisk and'Ограбление бизнеса · проверьте состав патруля'or nil,
  dispatchAction=dispatchAction~=nil,dispatchRp=dispatchAction~=nil and not dispatchAction.mega and not dispatchAction.radioOnly and cfg.dispatch_rp_enabled,
  inVehicle=s.inVehicle==true,guardRisk=guardRisk,contactDriver=model.copy(contactDriver),
  vehicleCfg=model.copy(v.env.settings())}
 local prompt=({finish='finish_offer_text',window_question='window_question_offer_text',window_knock='window_knock_offer_text'})[action]
 if action=='pursuit'and self.incident and self.incident.finishDeclined then prompt='pursuit_after_finish_text'end
 if prompt then proposal.label=M.expand(cfg[prompt],self:values())end
 if action=='finish'and self.car and self.car.stale then
  proposal.confirmationNote='Машина сейчас вне наблюдения. В предпросмотре сохранены последние данные машины и место этой остановки; потеря наблюдения не доказывает побег.'
 end
 for _,line in ipairs(prepared.lines)do if line:match('^/[rfdl]%s')or line:match('^/[rf]n%s')then proposal.report=true;break end end
 if proposal.report then
  proposal.reportValues=model.copy(self:values(options and options.cfg));proposal.confirmationTitle=proposal.confirmationTitle or'Подтверждение доклада'
  local effective=options and options.cfg or cfg
  local reportText=effective.templates[dispatchAction and dispatchAction.radio or action]or''
  if reportText:find('{crew}',1,true)and proposal.reportValues.crewNamesKnown==false then proposal.reportIncomplete='Подтвердите IC-имена экипажа через НЕТ → изменить данные. Ники не считаются паспортными данными.'end
  for _,r in ipairs(require('pa26_report_context').fields)do
   local value=proposal.reportValues[r[1]]
   if r[1]~='direction'and reportText:find('{'..r[1]..'}',1,true)and(not value or value==''or value=='Не задано'or value=='не определён')then proposal.reportIncomplete='Уточните поле «'..r[2]..'» через НЕТ → изменить данные.'end
  end
 end
 if action=='fast_pt'then
  proposal.ptTarget=model.copy(self.fastPtTarget)
  local t=proposal.ptTarget;proposal.label='Пометить /pt '..t.name..' [ID '..t.id..']?'
  proposal.confirmationNote=math.floor(t.distance)..' м · '..(t.source or'наблюдение PA')..'. Будет передана только /pt ID. Допустимость определяет сервер.'
 end
 if action=='dispatch_stolen'or action=='dispatch_stolen_backup'then
  local bulletin=self.env.bulletin and self.env.bulletin(self.now)
  proposal.bulletinLocked=true;proposal.bulletinRevision=bulletin and bulletin.revision or false
 end
 return proposal
end
function C:editReport(p,values)
 if not p or not p.report or p.life~=self.life or p.session~=self.state.session or p.ped~=self.state.ped or
  p.demo~=self.state.demo or not self.env.equal(p.cfg,self.env.settings())or not self.env.equal(p.vehicleCfg,self.env.vehicle.env.settings())or
  p.car and not vehicleModel.same(p.car,self.car)then return nil,'Ситуация или настройки изменились. Выберите доклад заново.'end
 local cfg=model.copy(p.groundCfg or p.cfg);cfg._report_values=model.copy(values)
 return self:propose(p.action,{cfg=cfg,request=p.groundContext,ground=p.groundData,handoff=p.handoff})
end
local sceneFields={'area','location','city','map_square','direction','directionKnown','local_tag','unit','crew','station','sector',
 'officer','gender','my_name','my_nick','rank','inVehicle','patrolStatus','taserCombatText','weapon'}
local carFields={'id','handle','generation','model_id','model_name','color1','color2','occupants','driver_id','driver_name','armed','stale'}
local driverFields={'id','ped','generation','name','armed','stale'}
local crewFields={'id','player_id','name','ic_name','verifiedPolice','available'}
local officerFields={'name','rank','department','callsign','city','gender'}
local colleagueFields={'station','skin','unitAuto','autoCallsign'}
local radioFields={'split_enabled','max_lines','continuation'}
local function sameFields(a,b,fields)
 if not a or not b then return a==b end
 for _,k in ipairs(fields)do if a[k]~=b[k]then return false end end
 return true
end
local function sameCrew(a,b)
 if not a or not b then return a==b end
 if #a~=#b then return false end
 for i=1,#a do if not sameFields(a[i],b[i],crewFields)then return false end end
 return true
end
local function sameColleagues(a,b)
 return sameFields(a,b,colleagueFields)and sameCrew(a and a.patrolCrew,b and b.patrolCrew)and
  sameCrew(a and a.nearbyOfficers,b and b.nearbyOfficers)
end
function C:bulletinRevision()
 if self.env.bulletinRevision then return self.env.bulletinRevision(self.now)end
 local bulletin=self.env.bulletin and self.env.bulletin(self.now)
 return bulletin and bulletin.revision or false
end
local function previewChanged(self,p,check,revision,vcfg)
 local s,action=self.state,p.action
 local c=self.car or self.lastCar or self.env.vehicle.selected
 local inc=self.incident
 local profile=self.env.profile()
 local colleagues=self.env.colleagueContext and self.env.colleagueContext()
 local bulletin=self:bulletinRevision()
 local course=self.env.vehicle:reportDirection(s,vcfg)
 local night=action=='approach'and core.finite(s.gameHour)and(s.gameHour<6 or s.gameHour>=21)or false
 local approach=action=='approach'and self.car and core.finite(self.car.distance)and self.car.distance<=vcfg.approach_distance
 local taser=action=='taser_warning'and(not self.env.taserActive or self.env.taserActive(s))and
  self.driverLive and core.finite(self.driverLive.distance)and self.driverLive.distance<=20 and
  (not self.lastDamage or(core.elapsed(self.now,self.lastDamage)or 0)>p.cfg.combat_ms)or false
 local old=check.preview
 if old and old.revision==revision and old.bulletin==bulletin and old.course==course and
  old.phase==self.phase and old.hasCar==(self.car~=nil)and old.night==night and old.approach==approach and old.taser==taser and
  old.warnings==self.tireWarnings and old.stopWarnings==self.stopWarnings and old.lastStopOrderAt==self.lastStopOrderAt and
  old.lastMegaphoneAt==self.lastMegaphoneAt and old.pursuitStarted==self.pursuitStarted and old.done==self.done[action]and
  old.stopArea==(inc and inc.area)and old.stopSquare==(inc and inc.square)and old.greeted==(inc and inc.greeted)and
  old.badge==(inc and inc.badge)and old.ud==(inc and inc.ud)and old.introduced==(inc and inc.introduced)and
  old.documents==(inc and inc.documentsRequested)and old.reason==(inc and inc.reasonExplained)and
  old.windowAwait==self.windowAwait and old.windowSkipped==self.windowSkipped and
  sameFields(old.state,s,sceneFields)and sameFields(old.state.radioText,s.radioText,radioFields)and
  sameFields(old.car,c,carFields)and sameFields(old.driver,self.driver,driverFields)and sameFields(old.live,self.driverLive,driverFields)and
  sameCrew(old.state.verifiedCrew,s.verifiedCrew)and
  (colleagues and old.colleagues==colleagues or sameColleagues(old.state.colleagues,s.colleagues))and
  (revision~=nil or self.env.equal(old.state.rpText,s.rpText)and sameFields(old.profile,profile,officerFields))then
  old.colleagues=colleagues
  return false
 end
 check.preview={revision=revision,state=s,colleagues=colleagues,profile=revision==nil and model.copy(profile)or nil,
  car=model.copy(c),driver=self.driver,live=self.driverLive,hasCar=self.car~=nil,bulletin=bulletin,course=course,phase=self.phase,
  night=night,approach=approach,taser=taser,warnings=self.tireWarnings,stopWarnings=self.stopWarnings,lastStopOrderAt=self.lastStopOrderAt,
  lastMegaphoneAt=self.lastMegaphoneAt,pursuitStarted=self.pursuitStarted,done=self.done[action],stopArea=inc and inc.area,stopSquare=inc and inc.square,
  greeted=inc and inc.greeted,badge=inc and inc.badge,ud=inc and inc.ud,introduced=inc and inc.introduced,documents=inc and inc.documentsRequested,
  reason=inc and inc.reasonExplained,windowAwait=self.windowAwait,windowSkipped=self.windowSkipped}
 return true
end
function C:valid(p,started,check)
 local s=self.state;local age=p and core.elapsed(self.now,p.at)
 local cfg,vcfg=self.env.settings(),self.env.vehicle.env.settings()
 if not p or p.life~=self.life or not safe(s)or p.session~=s.session or p.ped~=s.ped or p.demo~=s.demo or not age or age>(started and 600000 or cfg.toast_ms)then return false end
 local revision=check and self.env.revision and self.env.revision()
 if revision==nil or check.cfg~=cfg or check.vehicleCfg~=vcfg or check.revision~=revision then
  if not self.env.equal(p.cfg,cfg)or not self.env.equal(p.vehicleCfg,vcfg)then return false end
  if revision~=nil then check.cfg,check.vehicleCfg,check.revision=cfg,vcfg,revision end
 end
 if p.navigation then return self:groundContextValid(p,true)end
 if p.groundData and self.env.validGroundSource and not self.env.validGroundSource(p.groundData)then return false end
 if p.groundContext and not self:groundContextValid(p.groundContext,true)then return false end
 if p.carFree~=(carFree[p.action]==true)then return false end
 if p.contactDriver and not idSame(p.contactDriver,self:stopDriver(windowActions[p.action],p.cfg))then return false end
 if p.action=='fast_pt'and not self:validFastPt(p)then return false end
 if p.bulletinLocked and p.bulletinRevision~=self:bulletinRevision()then return false end
 if p.dispatchRp and p.inVehicle~=(s.inVehicle==true)then return false end
 if p.action=='dispatch_business'and cfg.robbery_guard and p.guardRisk~=(dispatch.officers(s)<cfg.robbery_min_officers)then return false end
 if not p.carFree and(not vehicleModel.same(p.car,self.car)or p.car.color1~=self.car.color1 or p.car.color2~=self.car.color2)then return false end
 if p.action=='risk_order'and p.car and p.car.occupants~=self.car.occupants then return false end
 if (orders[p.action]or p.action=='pursuit')and
  (not vehicleModel.same(p.car,self.env.vehicle.selected)or not idSame(p.driver,self:seatedDriver())or p.phase~=self.phase)then return false end
 if p.action=='risk_order'and p.car and(p.car.driver_id~=self.car.driver_id or p.car.driver_ped~=self.car.driver_ped)then return false end
 if p.needsPatrol then
  local patrol=self.env.vehicle.env.patrol and self.env.vehicle.env.patrol()
  if not patrol or patrol.status~='active'or p.patrol_id~=patrol.id then return false end
 end
 if p.action=='taser_warning'and(self.driverLive and self.driverLive.armed or cfg.pursuit_armed or self.state.taserCombatText)then return false end
 if p.action=='armed'and not started and not self:armedReportReady()then return false end
 if p.driver and not idSame(p.driver,self.driverLive)then return false end
 if not started and p.autoFlight and not self:canEscalateStop()then return false end
 if not started and p.repeatOffer and(self.targetStopped or self.repeatPaused or not cfg.repeat_megaphone or
  self.car and self.car.stale or p.action=='tire'and(not self.pursuitStarted or self.phase~='Преследование'))then return false end
 if p.assault and not self.attackConfirmed then return false end
 if not started then
  -- Passive HUD polling can reuse the verdict. Accepting and starting a
  -- send use valid() without a cache and rebuild the exact wire payload.
  if check and not previewChanged(self,p,check,revision,vcfg)then return check.previewValid end
  local ready=self:prepare(p.action,p.groundCfg)
  local valid=ready~=nil and radio.key(ready)==radio.key(p.prepared)
  if check then check.previewValid=valid end
  return valid
 end
 return true
end
function C:validOffer(p)
 local check=self.offerChecks[p]
 if not check then check={};self.offerChecks[p]=check end
 return self:valid(p,false,check)
end
function C:pruneOffers()
 local keep=0
 for _,p in ipairs(self.offers)do
  if self:validOffer(p)then keep=keep+1;self.offers[keep]=p end
 end
 for i=#self.offers,keep+1,-1 do self.offers[i]=nil end
end
function C:accept(p)
 if p and p.reportIncomplete then return nil,p.reportIncomplete end
 if p and p.navigation then
  if not self:valid(p)then return nil,'Выбор причины устарел.'end
  self.groundRequest=model.copy(p);self.offers={};return true
 end
 if self.intent or self.queued or not self:valid(p)then return nil,'Сцена, водитель, текст или настройки изменились. Подготовьте действие заново.'end
 self.intent=model.copy(p);self.offers={};return true
end
function C:validPlan(plan)
 local p=self.queued
 local driver=p and(p.contactDriver or p.driver)
 if driver then
  local live=self:observeDriver(driver)
  if not idSame(driver,live)then return false end
  if p.action=='armed'and not p.started and live.armed~=true then return false end
  if p.contactDriver then
   local radius=windowActions[p.action]and p.cfg.window_interaction_distance or p.vehicleCfg.approach_distance+2
   if not core.finite(live.distance)or live.distance>radius then return false end
  end
 end
 if p and windowActions[p.action]and self.env.driverSeated and not self.env.driverSeated(p.car,p.contactDriver)then return false end
 if p and (orders[p.action]or p.action=='pursuit')and self.env.driverSeated and not self.env.driverSeated(p.car,p.driver)then return false end
 return p and plan.copilotAction and plan.copilotAction.token==p.token and self:valid(p,p.started)and
  radio.key(plan)==table.concat(p.prepared.wires,'\0')and((not self.state.typing and not self.state.modal)or plan.rpStageWaiting==true)or false
end
function C:onExecution(kind,q,line)
 if not q.plan.copilotAction then
  if kind=='sent_line'and not q.demo and not q.plan.demo then self:observeManualCommand(line)end
  if kind=='completed'then self:observeContactBinding(q)end
 end
 if q.plan.vehicleAction and kind=='completed'then
  local old=self.env.vehicle.queued
  if old and old.token==q.plan.vehicleAction.token and old.target and vehicleModel.same(old.target,self.env.vehicle.selected)then
   if not vehicleModel.same(self.car,old.target)then self:reset('Ситуация начата через прежние инструменты.');self.car=model.copy(old.target)end
   if old.action=='traffic_stop'then self.phase='10-55';self.stopReportOffered=true;self.done.stop=true;self.startedAt=self.startedAt or self.now
   elseif old.action=='pursuit'then self.phase='Преследование';self.pursuitStarted=true;if not self.done.pursuit_mark then self.pinned='pursuit_mark'end;self.startedAt=self.startedAt or self.now
   elseif old.action=='finish'then self:reset('Ситуация завершена.');return end
   local slot=tonumber(old.action:match('^megaphone_(%d+)$'))
   local counted=self.env.settings().legacy_tire_enabled and slot and(settings.ids(self.env.settings().count_legacy_phrases,1,8)or{})[slot]
   if counted and self.phase then self.tireWarnings=math.min(self.env.settings().warning_count,self.tireWarnings+1);self.lastMegaphoneAt=self.now end
  end
 end
 local p=self.queued;if not p or not q.plan.copilotAction or q.plan.copilotAction.token~=p.token then return end
 if kind=='sent_line'or kind=='preview_line'then
  p.started=true
  if p.prepared.contactSteps[q.index]then self:incidentLine(p,q.index)end
  if orders[p.action]and not p.stopWarningEmitted and kind=='sent_line'and not(q.demo or q.plan.demo)and idSame(p.driver,self:seatedDriver())then
   p.stopWarningEmitted=true;self.lastStopOrderAt=self.now
   if p.action=='stop_order'and not self.phase then
    self.phase='10-55';p.phase=self.phase;self.startedAt=self.now;self.env.vehicle.phase=self.phase
   end
   if self.phase=='10-55'then
    self.repeatAt=self.now
    self.stopWarnings=math.min(p.cfg.stop_warning_count,(self.stopWarnings or 0)+1)
    local incident=self:beginIncident()
    if incident and self.stopWarnings==p.cfg.stop_warning_count then
     incident.flightSamples=0;incident.confirmedFlight=false;incident.flightAt=nil;incident.lastPoint=nil
    end
   end
  end
  if type(line)=='string'and line:match('^/su ')then p.suSent=true elseif type(line)=='string'and line:match('^/pt ')then p.ptSent=true end
 end
 if kind=='completed'then
  self.queued=nil;self.done[p.action]=true
  if p.action=='approach'then self.inspectedDriver=model.copy(p.driver)end
  if p.dispatchAction then self.lastDispatch={label=dispatch.byAction[p.action].label,demo=q.demo==true,action=p.action}end
  if p.groundData then
   if p.action=='explain_stop'then self.lastStopReason={ground=model.copy(p.groundData),context=model.copy(p.groundContext)}end
   if p.handoff then self.groundHandoff={kind=p.handoff,ground=model.copy(p.groundData),context=model.copy(p.groundContext)}end
  end
  if p.action=='stop_order'then
   self.phase=self.phase or'10-55';self.startedAt=self.startedAt or self.now
   self.lastStopOrderAt=self.lastStopOrderAt or self.now;self.repeatAt=self.repeatAt or self.now
   self:beginIncident()
  elseif p.action=='stop'then self.phase='10-55';self.stopReportOffered=true
  elseif p.action=='pursuit'or p.action=='foot'then
   self.phase=p.action=='pursuit'and'Преследование'or'10-57 FOXTROT'
   self.pursuitStarted=true
   if not self.done.pursuit_mark then self.pinned='pursuit_mark'end
   if p.action=='pursuit'then self.motion=nil end
  elseif p.action=='high_risk'then self.phase='10-66'
  elseif p.action=='combat'then if self.attackConfirmed then self.pinned='combat_wanted'end
  elseif fast[p.action]then self.pinned=p.action~='pursuit_mark'and'pursuit_mark'or nil;self.followupAt=self.now;if self.phase=='10-57 FOXTROT'and self.env.settings().taser_offer then self.pendingTaser=true end
  elseif p.action=='finish'or p.action=='lost'then self:reset('Ситуация завершена.');self.env.vehicle.phase=nil;return end
  if p.action=='tire'then self.tireWarnings=math.min(self.env.settings().warning_count,self.tireWarnings+1);self.lastMegaphoneAt=self.now;self.repeatAt=self.now end
  if self.phase~='10-55'then self.windowAwait=nil end
  self.env.vehicle.phase=self.phase
 elseif kind=='cancelled'then
  self.queued=nil;self.dismissed[p.action]=true
  self:rememberPartial(p)
 end
end
function C:offer(action,repeatOffer)
 if self.done[action]or self.dismissed[action]or self.intent or self.queued then return end
 if self.state.colleagues and self.state.colleagues.ownCruiserRole=='driver'and self.env.settings().adam_driver_mute_radio and
  ({stop=true,pursuit=true,foot=true,high_risk=true})[action]then return end
 for _,p in ipairs(self.offers)do if p.action==action then return end end
 local p=self:propose(action)
 if p and not p.rpVariants then
  p.repeatOffer=repeatOffer==true;p.autoFlight=action=='pursuit'and self:canEscalateStop()or nil
  if p.prepared then
   local revision=self.env.revision and self.env.revision()
   local cfg,vcfg=self.env.settings(),self.env.vehicle.env.settings()
   local check={cfg=cfg,vehicleCfg=vcfg,revision=revision,previewValid=true}
   previewChanged(self,p,check,revision,vcfg);self.offerChecks[p]=check
  end
  self.offers[#self.offers+1]=p
 end
end
function C:shown(token)
 local q=self.windowAwait
 if q and token==q.token and not q.shownAt and self:windowTiming(q)then q.shownAt=self.now end
 for _,p in ipairs(self.offers)do if p.token==token then p.seen=true end end
end
function C:decide(token,yes)
 local q=self.windowAwait
 if q and token==q.token then return self:windowAnswer(yes and'open'or'closed',token)end
 for i,p in ipairs(self.offers)do if p.token==token and p.seen then
  table.remove(self.offers,i);if yes then return self:accept(p)end
  if p.action=='finish'and self.incident then
   self.incident.finishDeclined=true;self.dismissed.finish=true
   if self.env.settings().flee_offer and self:canEscalateStop()then self.incident.pursuitOffered=true;self.dismissed.pursuit=nil;self:offer('pursuit')end
   return true
  end
  self.dismissed[p.action]=true;if p.action=='stop_order'or p.action=='tire'then self.repeatAt=self.now end;if fast[p.action]then self.pinned=p.action end;return true
 end end;return nil,'Предложение устарело.'
end
function C:candidates()
 if self.state and self.state.ownUi then return{}end
 local out={};local answer=self:windowCandidate()
 if answer then out[#out+1]=answer end
 for _,p in ipairs(self.offers)do if self:validOffer(p)then
   out[#out+1]={owner='vehicle',token=p.token,mode='confirm',title=p.label,status=self.phase=='10-55'and('10-55 · Требования остановиться: '..tostring(self.stopWarnings or 0)..'/'..self.env.settings().stop_warning_count)or self.phase or'Машина выбрана',body=p.navigation and'Откроется отдельное окно выбора основания. Пока ничего не отправляется.'or(p.confirmationNote and p.confirmationNote..'\n'or'')..table.concat(p.prepared.lines,'\n'),
   full=true,priority=p.action=='combat'and 100 or p.action=='armed'and 50 or contactActions[p.action]and 40 or 35,serial=p.at+p.life,remaining=math.max(0,self.env.settings().toast_ms-(core.elapsed(self.now,p.at)or 0)),duration=self.env.settings().toast_ms,
   unseen=not p.seen,yes=p.navigation and'Выбрать причину (Y)'or'Выполнить (Y)',no='Позже (N)',shortcut={key=0,ctrl=false,alt=false,shift=false},hint=p.repeatOffer and'N — отложить на заданный интервал. «Пауза /m» в карточке прекращает повторы. Отправка только после ДА.'or'Только после ДА. N откладывает действие; повторы /m отключаются в карточке и настройках. Предпросмотр: F4.'}
 end end;return out
end
function C:tick(s,now)
 if s.incapacitated then
  self.state=model.copy(s);self.now=now;self:cancel('Персонаж ранен. Ситуация и счётчики сохранены.');return
 end
 local old=self.state
 if old and old.incapacitated and old.session==s.session and old.local_nick==s.local_nick then old=model.copy(old);old.ped=s.ped;old.alive=s.alive end
 local age=self.now and core.elapsed(now,self.now)
 if old and(not age or old.session~=s.session or old.ped~=s.ped or old.demo~=s.demo or not s.alive)then self:reset('Сцена изменилась.')end
 self.state=model.copy(s);self.now=now
 local car=self.env.vehicle.selected
 if not car and self.car and self.phase=='10-55'and self.env.vehicle.retainedByStream then
  self.lastCar=self.lastCar or model.copy(self.car);self.car=model.copy(self.lastCar);self.car.stale=true;self.car.distance=nil
 elseif not car and self.car and self.env.vehicle.retainedByStream and self:inPursuit()and self.driver then
  local retained=self:observeDriver(self.driver)
  if retained then self.car.stale=true;self.car.distance=nil
  else self:reset('Наблюдение цели погони потеряно.');self.env.vehicle.phase=nil end
 elseif(car or self.car)and not vehicleModel.same(car,self.car)then self:reset('Выбрана другая машина.');self.car=model.copy(car)
 else self.car=model.copy(car)end
 local cfg=self.env.settings()
 if not cfg.enabled or not safe(s)then self:cancel('Игра или Copilot недоступны.');self.motion=nil;self.stillAt=nil;return end
 if not self.car then self:dispatch();return end
 self.startedAt=self.startedAt or now
 local c=self.car
 local danger=require('pa26_colleagues').guard(cfg,s.area,0,false)~=nil
 if self.pursuitStarted and self.lastArea and not self.wasDanger and danger then self.enteredDangerInPursuit=true end
 self.lastArea=s.area;self.wasDanger=danger
 if not self.phase and self.env.vehicle.phase then self.phase=self.env.vehicle.phase;self.pursuitStarted=self.phase=='Преследование'or self.phase=='10-57 FOXTROT'end
 if c.driver_id~=nil then
  local live=self.env.driver(c.driver_id)
  if live and live.ped==c.driver_ped then
   if self.hadDriver and not idSame(self.driver,live)then self:reset('Водитель сменился.');self.env.vehicle.phase=nil;self.car=c end
   self.driver=model.copy(live);self.lastDriverSeen=now;self.hadDriver=true;if coord(live)then self.lastDriverPoint={x=live.x,y=live.y,z=live.z}end
  end
 end
 self.driverLive=self.driver and self:observeDriver(self.driver)or nil
 local account=self.driver and(self.env.driverAccount and self.env.driverAccount(self.driver.id)or self.env.driver(self.driver.id))
 if account and not idSame(self.driver,account)then self:reset('ID водителя сменил владельца.');self.env.vehicle.phase=nil;return end
 if self.driver and self.driverLive and not idSame(self.driver,self.driverLive)then self:reset('ID водителя сменил владельца.');self.env.vehicle.phase=nil;return end
 self:incidentStep(s,now)
 if c.stale then
  self.motion=nil;self.stillAt=nil
  if cfg.fast_wanted and self.pinned and self.driverLive and(not self.followupAt or(core.elapsed(now,self.followupAt)or 0)>=cfg.followup_cooldown_ms)then self:offer(self.pinned)end
  self:pruneOffers()
  self:dispatch();return
 end
 local mail=self.damageMail;self.damageMail=nil
 if mail and mail.session==s.session and(core.elapsed(now,mail.at)or math.huge)<=cfg.combat_ms then
  self.lastDamage=now;if self.driver and mail.id==self.driver.id then self.attackConfirmed=true end;self:offer('combat')
 end
 if self:armedReportReady()then self:offer('armed')end
 local own=self.env.vehicle.own
 local ownMoved=distance(own,self.ownMotion)
 if not self.ownMotion or ownMoved and ownMoved>=cfg.stationary_delta then self.ownMotion=coord(own)and{x=own.x,y=own.y,z=own.z}or nil;self.ownStillAt=now end
 local ownStill=not s.inVehicle or(coord(own)and self.ownStillAt and(core.elapsed(now,self.ownStillAt)or 0)>=cfg.stop_ms)
 local moved=distance(c,self.motion);local sampleAge=self.motion and core.elapsed(now,self.motion.at)
 if not self.motion or not sampleAge or moved and moved>=cfg.stationary_delta then self.motion={x=c.x,y=c.y,z=c.z,at=now};self.stillAt=now end
 local still=coord(c)and self.stillAt and(core.elapsed(now,self.stillAt)or 0)or 0
 local stopped=still>=cfg.stop_ms
 if self.targetStopped and not stopped and not self.done.stop then
  self.stopReportOffered=false;self.done.stop=nil;self.dismissed.stop=nil
 end
 self.targetStopped=stopped
 if self.phase=='10-55'then
  if cfg.stationary_offer and not self.stopReportOffered and ownStill and c.distance<=cfg.stop_distance and still>=cfg.stop_ms then self:offer('stop')end
  if cfg.approach_offer and not self:stopContactStarted()and not s.inVehicle and c.distance<=self.env.vehicle.env.settings().approach_distance then self:offer('approach')end
  if cfg.flee_offer and(cfg.immediate_flight_offer or self.incident and self.incident.finishDeclined)and self:canEscalateStop()then self:offer('pursuit')end
 end
 local exited=self.hadDriver and c.driver_known==true and c.driver_id==nil and self.driverLive~=nil
 if exited and cfg.exit_offer and(self.phase=='10-55'or self.phase=='Преследование')then
  if self.phase=='10-55'then self:offer('return_car')end
  if self.phase=='Преследование'or(self.driverLive.distance or 0)>cfg.foot_distance and(distance(self.driverLive,self.lastDriverPoint)or 0)>=cfg.stationary_delta then self:offer('foot')end
 end
 if cfg.high_risk_offer and self.phase=='Преследование'and c.driver_known==true and c.distance<=cfg.risk_distance and still>=cfg.risk_stop_ms and not exited then self:offer('high_risk')end
 if self.pendingTaser then self:offer('taser_warning')end
 local repeatingPursuit=self.pursuitStarted and self.phase=='Преследование'
 local repeatDelay=repeatingPursuit and cfg.warning_cooldown_ms or cfg.stop_warning_cooldown_ms
 local canRepeat=repeatingPursuit or(not self.phase or self.phase=='10-55')and(self.stopWarnings or 0)<cfg.stop_warning_count and self:seatedDriver()~=nil
 if cfg.repeat_megaphone and canRepeat and not self.repeatPaused and not stopped and moved and moved>=cfg.stationary_delta and
  self.repeatAt and(core.elapsed(now,self.repeatAt)or 0)>=repeatDelay and not self.intent and not self.queued then
  local action=repeatingPursuit and'tire'or'stop_order'
  self.done[action]=nil;self.dismissed[action]=nil;self.repeatAt=now;self:offer(action,true)
 end
 if cfg.fast_wanted and self.pinned and not self.done[self.pinned]and self.driverLive and
  (not self.followupAt or(core.elapsed(now,self.followupAt)or 0)>=cfg.followup_cooldown_ms)then self:offer(self.pinned)end
 self:pruneOffers()
 self:dispatch()
end
function C:dispatch()
 local s,now=self.state,self.now
 if self.intent then
  local p=self.intent
  local waiting=s.busy or s.modal or s.typing or s.recording or s.wheel or s.alertPending
  if not (waiting and self:validOffer(p) or not waiting and self:valid(p))then self.intent=nil
  elseif not waiting then
   self.intent=nil;local b=model.newBinding(999999991);b.name='Copilot · '..p.action;b.stat='none'
   local plan={binding=b,requirements={target=false,closest=false},session=p.session,createdAt=now,demo=p.demo,has_command=true,
    steps=model.copy(p.prepared.steps),lines=model.copy(p.prepared.lines),wire=model.copy(p.prepared.wires),rpSignature=p.prepared.rpSignature,textSignature=p.prepared.textSignature,
    automatic={kind='copilot'},copilotAction={token=p.token,routineRadio=p.action=='patrol_continue'or p.action=='armed'or swatActions[p.action]==true}}
   self.queued=p;local ok,err=self.env.start(plan);if not ok then self.queued=nil;if self.env.notice then self.env.notice(err)end end
  end
 end
end
function C:view()
 local cfg=self.env.settings();local text=cfg.tire_zero
 if self.tireWarnings>=cfg.warning_count then text=cfg.tire_done elseif self.tireWarnings>=cfg.ooc_warning_count then text=cfg.tire_partial end
 text=text:gsub('{warnings}',tostring(self.tireWarnings)):gsub('{warning_count}',tostring(cfg.warning_count)):gsub('{ooc_warning_count}',tostring(cfg.ooc_warning_count))
 local s=self.state;local live=s and s.session and s.alive and s.focused and not s.paused and not s.blocked and s.onDuty
 local patrol=s and s.patrolActive;local visible=cfg.enabled and cfg.hud and live and self.hiddenLife~=self.life and(self.car~=nil or self.phase~=nil or patrol or cfg.always_show_on_duty and s.inVehicle)or false
 local phase=self.phase
 local contact=self.incident or{}
 local windowReady,windowRemaining=self:windowTiming(self.windowAwait)
 local cooldownMs=phase=='10-55'and cfg.stop_warning_cooldown_ms or cfg.warning_cooldown_ms
 local cooldownAt=phase=='10-55'and self.lastStopOrderAt or phase~='10-55'and self.lastMegaphoneAt
 local cooldown=cooldownAt and math.max(0,cooldownMs-(core.elapsed(self.now,cooldownAt)or cooldownMs))or 0
 local combat=self.lastDamage and(core.elapsed(self.now,self.lastDamage)or math.huge)<=cfg.combat_ms or false
 local title=({['10-55']='ТРАФИК-СТОП 10-55 · КОД 4',['10-66']='ОСТАНОВКА 10-66 · КОД 3',['Преследование']='ПОГОНЯ 10-57 VICTOR · КОД 3',['10-57 FOXTROT']='ПЕШАЯ ПОГОНЯ · КОД 3'})[phase]or(s and s.patrolStatus=='paused'and'ПАТРУЛЬ · ПАУЗА'or patrol and'ПАТРУЛЬ · КОД 4'or'ОПЕРАТИВНЫЕ ДЕЙСТВИЯ')
 if combat then title='ПОПАДАНИЕ ПО ОФИЦЕРУ · CODE 0'end
 return{visible=visible,phase=phase,statusTitle=title,statusCode=combat and 0 or(phase=='10-66'or phase=='Преследование'or phase=='10-57 FOXTROT')and 3 or 4,car=model.copy(self.car),driver=model.copy(self.driver),values=s and self:values()or nil,
  stopWarnings=self.stopWarnings or 0,stopWarningLimit=cfg.stop_warning_count,stopWarningStatus='Требования остановиться: '..tostring(self.stopWarnings or 0)..'/'..cfg.stop_warning_count,
  colleagues=self.state and model.copy(self.state.colleagues),pinned=self.pinned,tireWarnings=self.tireWarnings,tireStatus=text,
  duration=math.floor((self.startedAt and core.elapsed(self.now,self.startedAt)or 0)/1000),cooldown=cooldown,
  moscowTime=self.state and self.state.moscowTime,raidAllowed=self.state and self.state.moscowTime and self.state.moscowTime.hour*60+self.state.moscowTime.min>=cfg.raid_start_hour*60 and self.state.moscowTime.hour*60+self.state.moscowTime.min<cfg.raid_end_hour*60,
  repeatPaused=self.repeatPaused,combat=combat,attackConfirmed=self.attackConfirmed,windowActive=self.phase=='10-55',windowAwait=windowReady~=nil,windowReady=windowReady,windowRemaining=windowRemaining,windowReply=self.windowReply,windowSkipped=self.windowSkipped,
  contactIntroduced=contact.introduced,documentsRequested=contact.documentsRequested,documentsChecked=contact.documentsChecked,reasonExplained=contact.reasonExplained,
  windowVehicle=self:windowVehicle(),contactAvailable=not not self:stopDriver(false),
  stolen=self.env.bulletin and self.env.bulletin(self.now)}
end
require('pa26_copilot_incident').install(C)
require('pa26_fast_pt').install(C)
return M
