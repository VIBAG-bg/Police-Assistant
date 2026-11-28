local core=require 'pa26_core'
local model=require 'pa26_bindings'
local fixture=require 'support.fixture'
local function read(name)
    local f=assert(io.open('presets/pa-'..name..'.json','rb'))
    local text=f:read('*a');f:close();return TEST_JSON_DECODE(text)
end
local bindPreset,settingsPreset=read('binds'),read('settings')
local function game(lib,separate)
    local s=fixture({demo=false,library=lib or model.defaults(core.defaults()),productionWindows=separate,categoryWheel=true})
    s.step()
    if s.frames[1].condition()then s.commands.pa26();s.step()end
    return s
end
local function click(s,label)
    s.click=label;s.render();eq(s.click,nil,label)
    check(not s.hasLog('Ошибка интерфейса'),table.concat(s.logs,'\n'))
end
local function submit(s,backend,raw)
    if backend=='native'then
        s.chat=true;s.chatText=codec.encode(raw);s.step()
        eq(s.events.onSendCommand(s.chatText),false,'A manual command is held by PA')
        s.chat=false
    else
        local payload=encodeJson({schema=1,page='release0474',chat=false,dialog=false,busy=false,
            events={{id=1,kind='local',text=raw,session=s.chatBridge.env.session()}}})
        check(s.chatBridge:exchange(payload,s.now));s.step();check(s.chatBridge:exchange(payload,s.now))
    end
    s.step();s.step()
end
local pa='Помощник розыска PA##wanted-route-pa'
local pass='Обычное окно игры (/su)##wanted-route-game'
for _,backend in ipairs({'native','cef'})do
    for _,raw in ipairs({'/su','/su 37','/SU  37  1 2'})do
        local s=game()
        submit(s,backend,raw)
        local studio=s.workspace.studio
        eq(assert(studio.wantedRouteChoice).raw,raw)
        eq(studio:modalIntent().title,'Как оформить розыск (/su)?')
        eq(#s.sent,0)
        click(s,pass);eq(#s.sent,0,'Successive game frame owns transmission')
        s.step();s.step()
        eq(#s.sent,1);eq(s.sent[1].line,raw);eq(studio.wantedRouteChoice,nil);eq(studio.caseForm,nil)
        onScriptTerminate(s.script)
    end
end
for _,cancel in ipairs({'button','escape','expired','focus','account'})do
    local s=game();s.commands.su('37');s.step()
    local studio=s.workspace.studio;check(studio.wantedRouteChoice)
    if cancel=='button'then click(s,'Отмена##wanted-route-cancel')
    elseif cancel=='escape'then s.step(16,{[0x1b]=true})
    elseif cancel=='expired'then s.step(60001)
    elseif cancel=='focus'then onWindowMessage(0x0008,0)
    else s.name='Other_Account';click(s,pass)end
    s.step();eq(#s.sent,0,cancel);eq(studio.wantedRouteChoice,nil)
    onScriptTerminate(s.script)
end
local s=game(nil,true)
s.commands.su('');s.step();check(s.workspace.studio.wantedRouteChoice)
click(s,pa);s.step();s.step()
check(s.windows['Police Assistant · Розыск##pa26-wanted'])
eq(s.workspace.studio.caseForm,nil,'Bare /su can open PA without a selected player')
eq(#s.sent,0);onScriptTerminate(s.script)
local disabled=model.defaults(core.defaults());disabled.procedures.wanted_intercept=false
s=game(disabled);s.commands.su('');s.step();s.step()
eq(s.workspace.studio.wantedRouteChoice,nil);eq(s.sent[1].line,'/su');eq(#s.sent,1)
onScriptTerminate(s.script)

for _,inCar in ipairs({false,true})do for _,department in ipairs({'LSPS',''})do
    local lib=model.defaults(core.defaults())
    lib.profile.name='Анна Тестова';lib.profile.department=department;lib.profile.rank='Инспектор';lib.profile.gender='female'
    s=game(lib);s.vehicle=inCar;s.step()
    s.commands.su('37 1 2');s.step();click(s,pa);s.step();s.step()
    local f=assert(s.workspace.studio.caseForm)
    eq(f.reason_id,'01.02');eq(f.inVehicle,inCar);eq(#s.sent,0)
    f.passport_seen='yes';f.mask='no';f.life_ack=true;f.ic_name='Анна Тестова';f.passport_number='1234'
    local p,why=s.caseForms:preview(f);check(p,why)
    local full=table.concat(p.lines,' ')
    check(full:find(inCar and 'к бортовому компьютеру'or 'служебный планшет',1,true))
    if department~=''then check(full:find(department,1,true))end
    check(full:find('зажала кнопку',1,true));check(full:find('проверенный номер паспорта',1,true))
    for _,line in ipairs(p.lines)do check(not line:find('  ',1,true));check(#codec.encode(line)<=core.WIRE_LIMIT)end
    eq(p.lines[#p.lines],'/su 37 1 2')
    local profile,missing=s.caseForms:templatePreview('/do {rank} {my_name} из {department}, фамилия {my_lastname}.',f)
    check(not missing);check(profile:find('Инспектор Анна Тестова',1,true));check(profile:find('фамилия Тестова',1,true))
    check(not profile:find(' ,',1,true))
    local clean,absent=s.caseForms:templatePreview(lib.procedures.clear_chain_rp,f)
    check(not absent);check(not clean:find(' .',1,true));check(not clean:find('  ',1,true))
    onScriptTerminate(s.script)
end end

local action=require 'pa26_manual_actions'
local body=action.defaults().rules.bodycamera
eq(body.rp,settingsPreset.settings.data.settings.manual_actions.rules.bodycamera.rp)
check(body.enabled and not body.prefer_bind)
for _,scenario in ipairs({{'native',true},{'cef',false}})do
    s=game();submit(s,scenario[1],'/bodycamera')
    local studio=s.workspace.studio
    check(studio.manualAction and studio.manualAction.head=='bodycamera')
    eq(studio:modalIntent().title,'Отыграть действие перед командой?')
    check(table.concat(studio.manualAction.lines,' '):find('AXON Body 3',1,true))
    eq(#s.sent,0)
    click(s,scenario[2] and'ДА — отыграть RP и выполнить##confirm-yes'or'НЕТ — выполнить сразу без RP##confirm-no')
    eq(#s.sent,0)
    for _=1,16 do s.step(1600)end
    eq(s.sent[#s.sent].line,'/bodycamera')
    if scenario[2]then
        check(#s.sent>=3);check(s.sent[1].line:find('AXON Body 3',1,true))
    else eq(#s.sent,1)end
    eq(studio.manualAction,nil);onScriptTerminate(s.script)
end
local wheelLib=model.defaults(core.defaults())
for _,row in ipairs(bindPreset.bindings)do if row.id==19 then
    local b=model.copy(row);b.skip_confirmation=true
    wheelLib.bindings[#wheelLib.bindings+1]=b;wheelLib.next_id=20
end end
s=game(wheelLib);s.vehicle=true;s.step()
local catalog=require('pa26_wheel').build(s.workspace.library,1,true,{inVehicle=true})
check(s.runtime.env.startWheelBinding(assert(catalog.byId[19]),nil))
for _=1,18 do s.step(1600);eq(s.workspace.studio.manualAction,nil)end
local commands=0
for _,row in ipairs(s.sent)do if row.line=='/bodycamera'then commands=commands+1 end end
eq(commands,1);onScriptTerminate(s.script)

-- Only published/active IC text is audited. Legacy migration matches and
-- localized UI titles are never passed to the chat executor.
local banned={'rp-ситуац','ooc-зв','по rp','необходимо проверить по базе','кпк'}
local function audit(text,label)
    for line in(text..'\n'):gmatch('(.-)\n')do
        local message=model.casefold(line:match('^%s*(.-)%s*$'))
        if not message:match('^/n%s')and not message:match('^@wait%(')then
            for _,term in ipairs(banned)do check(not message:find(term,1,true),label..': '..line)end
        end
    end
end
local author=require 'pa26_author_rp'
for _,row in ipairs(bindPreset.bindings)do
    audit(row.script,row.author_ref);audit(author.bindings[tostring(row.id)].script,row.author_ref)
    local rc=row.rp_context
    for _,key in ipairs({'foot_script','bike_script'})do if rc and rc[key]then audit(rc[key],row.author_ref..'/'..key)end end
end
local proc=require 'pa26_procedure_settings'
local data=settingsPreset.settings.data
local defaults=proc.defaults()
for _,r in ipairs(proc.rpFields)do audit(defaults[r[1]],r[1]);audit(data.procedures[r[1]],r[1])end
local function templates(rows)
    for key,value in pairs(rows)do
        if key~='ooc_hint'and key~='window_hint'and key~='hint_bike' then audit(value,key)end
    end
end
templates(require('pa26_dispatch').defaults)
templates(require('pa26_copilot_settings').defaults().templates)
templates(data.vehicle.copilot.templates)
for key,rule in pairs(data.settings.manual_actions.rules)do audit(rule.rp,key)end
for _,row in ipairs(require('pa26_rp_presets').items)do audit(row.text,row.label)end
