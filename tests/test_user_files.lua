local filesModule=require 'pa26_user_files'
local model=require 'pa26_bindings'
local core=require 'pa26_core'
local cfg=core.defaults()
local json={encode=function(v)return TEST_JSON_ENCODE(v)end,decode=function(v)return TEST_JSON_DECODE(v)end}
local base='personal'
local original=model.defaults(cfg)
original.profile.name='Private_Officer';original.partners={{id=1,nickname='Private_Partner',callsign='P-17'}};original.next_partner_id=2
original.notes[1].body='Private note';original.bindings[1].name='Мой сохранённый бинд';original.bindings[1].shortcut={key=0x51,ctrl=true,alt=false,shift=false}
local legacy=json.encode(original)
local function fixture(seed)
    local state={data=model.copy(seed or{[base..'_library.json']=legacy}),writes={},changes=0}
    local function change(name,path)
        state.changes=state.changes+1
        if state.off then return false end
        if state.crashAt and state.changes==state.crashAt then state.off=true;return false end
        if state.failAt and state.changes==state.failAt then return false end
        if state.failPath==path then return false end
        state.writes[#state.writes+1]={name=name,path=path};return true
    end
    state.fs={exists=function(p)if state.off then return nil end;return state.data[p]~=nil end,
        read=function(p)if state.off then return nil end;return state.data[p]end,
        write=function(p,text)if not change('write',p)then return nil end;state.data[p]=state.partialAt==state.changes and text:sub(1,math.floor(#text/2))or text;return true end,
        remove=function(p)if not change('remove',p)then return nil end;state.data[p]=nil;return true end,
        rename=function(a,b)if not change('rename',b)or not state.data[a]or state.data[b]then return nil end;state.data[b]=state.data[a];state.data[a]=nil;return true end}
    state.open=function()return filesModule.new(base,json,cfg,state.fs)end
    return state
end
local function read(state,kind)return json.decode(assert(state.data[base..'_'..kind..'.json']))end
local function coherent(state,expected)
    local b,n,s=read(state,'binds'),read(state,'notes'),read(state,'settings')
    eq(b.bindings[1].name,expected.bindings[1].name);eq(b.bindings[1].shortcut.key,expected.bindings[1].shortcut.key)
    eq(n.notes[1].body,expected.notes[1].body);eq(s.data.profile.name,expected.profile.name)
    check(not b.notes and not b.profile and not b.settings and not b.partners)
    check(not n.bindings and not n.profile and not n.settings and not n.partners)
    check(not s.data.bindings and not s.data.notes and not s.data.wheel)
end
local state=fixture();local storage=state.open();local lib,warnings,fresh=storage:load()
check(fresh);check(not lib.settings.help.welcome);eq(#warnings,0);eq(lib.profile.name,original.profile.name);check(storage:save(lib))
coherent(state,original);eq(state.data[base..'_library.json'],legacy,'migration changed the original backup')
local active=model.copy(state.data)
local cleanInstall=fixture({});local newStore=cleanInstall.open()
local newLib,_,first=newStore:load();check(first and newLib.settings.help.welcome)
newLib.settings.help.welcome=false;check(newStore:save(newLib));check(not cleanInstall.open():load().settings.help.welcome)
storage=state.open();lib,warnings,fresh=storage:load();check(not fresh);eq(#warnings,0)
local bindsBefore=state.data[base..'_binds.json'];local settingsBefore=state.data[base..'_settings.json']
state.writes={};lib.notes[1].body='Новая заметка';check(storage:save(lib))
eq(state.data[base..'_binds.json'],bindsBefore);eq(state.data[base..'_settings.json'],settingsBefore)
for _,op in ipairs(state.writes)do check(not op.path:find('_binds.json',1,true)and not op.path:find('_settings.json',1,true))end
state.writes={};check(storage:save(lib));eq(#state.writes,0,'unchanged save must not write any file')
lib.bindings[1].name='Новый бинд';local notesBefore=state.data[base..'_notes.json'];check(storage:save(lib));eq(state.data[base..'_notes.json'],notesBefore)

-- Exchange payloads contain exactly the requested kind, including one-item export.
for _,kind in ipairs({'binds','notes'})do
    local payload=assert(filesModule.exchange(lib,kind,1));local field=kind=='binds'and'bindings'or'notes'
    eq(#payload[field],1);check(not payload.profile and not payload.settings and not payload.partners)
    check(kind=='binds'and not payload.notes or kind=='notes'and not payload.bindings)
    check(filesModule.decodeExchange(json.encode(payload),json,kind))
    check(not filesModule.decodeExchange(json.encode(payload),json,kind=='binds'and'notes'or'binds'))
    payload.profile={name='leak'};check(not filesModule.validate(kind,payload))
    local old=assert(filesModule.decodeExchange(legacy,json,kind));check(not old.profile and not old.partners)
end
check(not filesModule.exchange(lib,'all'));check(not filesModule.exchange(lib,'binds',999))
check(not filesModule.decodeExchange(string.rep('[',25),json,'binds'))
check(not filesModule.decodeExchange('{}\0',json,'notes'))

-- Existing backup recovers only its own kind; missing/corrupt files never resurrect
-- the stale monolithic snapshot or silently overwrite a user's notes.
state=fixture(active);state.data[base..'_binds.json.bak']=state.data[base..'_binds.json'];state.data[base..'_binds.json']='broken'
storage=state.open();lib,warnings,fresh=storage:load();eq(lib.bindings[1].name,original.bindings[1].name);check(#warnings>0);check(not storage.blocked)
state=fixture(active);state.data[base..'_notes.json']='broken';storage=state.open();lib,warnings,fresh=storage:load()
check(storage.blocked);check(not fresh);local bad=state.data[base..'_notes.json'];check(not storage:save(lib));eq(state.data[base..'_notes.json'],bad)
state=fixture(active);state.data[base..'_notes.json']=nil;storage=state.open();lib,warnings,fresh=storage:load();check(storage.blocked);check(not storage:save(lib))
state=fixture();state.data[base..'_binds.json']=active[base..'_binds.json'];storage=state.open();lib,warnings,fresh=storage:load();check(storage.blocked)
state=fixture();state.data[base..'_library.json']='broken';storage=state.open();lib,warnings,fresh=storage:load();check(storage.blocked);check(not storage:save(lib))

-- An edit outside PA is not overwritten by a stale in-memory copy.
state=fixture(active);storage=state.open();lib=storage:load();state.data[base..'_binds.json']='external edit';lib.bindings[1].name='Local edit'
check(not storage:save(lib));eq(state.data[base..'_binds.json'],'external edit')
state=fixture(active);storage=state.open();lib=storage:load();state.data[base..'_notes.json']='external note'
lib.bindings[1].name='Local edit';lib.profile.name='Local profile'
check(not storage:save(lib));eq(state.data[base..'_notes.json'],'external note')

-- Inject a process/power loss before each filesystem mutation during both the
-- initial migration and a three-file edit. Restart must recover a complete state.
local changed=model.copy(original);changed.profile.name='Changed_Officer';changed.bindings[1].name='Изменённый бинд';changed.notes[1].body='Изменённая заметка'
local probes=0
local recoverySeeds={};local seenRecovery={}
for _,migration in ipairs({true,false})do
    local baseline=migration and{[base..'_library.json']=legacy}or active
    local probe=fixture(baseline);local writer=probe.open();writer:load();check(writer:save(migration and original or changed))
    local operations=probe.changes
    for failure=1,operations+1 do
        state=fixture(baseline);storage=state.open();storage:load();state.crashAt=failure
        local saved=storage:save(migration and original or changed)
        local decision=state.data[base..'_files_pending.json']
        if decision then
            local tx=TEST_JSON_DECODE(decision);local key=tostring(migration)..':'..tx.phase..':'..tostring(state.data[base..'_binds.json'])
            if not seenRecovery[key]then recoverySeeds[#recoverySeeds+1]=model.copy(state.data);seenRecovery[key]=true end
        end
        state.off=false;state.crashAt=nil
        local restarted=state.open();local recovered,notes,isFresh=restarted:load()
        check(not restarted.blocked,'restart blocked at '..failure..': '..tostring(restarted.blocked))
        if isFresh then check(restarted:save(recovered))end
        if migration then coherent(state,original)
        elseif recovered.profile.name==changed.profile.name then coherent(state,changed)
        else coherent(state,original)end
        eq(state.data[base..'_library.json'],legacy)
        probes=probes+1
    end
end
check(probes>50)

-- A second interruption during recovery itself is also repeatable.
local recoveryProbes=0
for _,seed in ipairs(recoverySeeds)do
    local probe=fixture(seed);local restarted=probe.open();local recovered,_,fresh=restarted:load()
    check(not restarted.blocked);local steps=probe.changes
    for failure=1,steps do
        state=fixture(seed);state.crashAt=failure;local interrupted=state.open();interrupted:load()
        state.off=false;state.crashAt=nil;restarted=state.open();recovered,_,fresh=restarted:load()
        check(not restarted.blocked,'second recovery failed: '..tostring(restarted.blocked))
        if fresh then check(restarted:save(recovered))end
        coherent(state,recovered.profile.name==changed.profile.name and changed or original)
        eq(state.data[base..'_library.json'],legacy);recoveryProbes=recoveryProbes+1
    end
end
check(recoveryProbes>30)

-- Short writes are detected before commit, including both transaction decisions.
local probe=fixture(active);storage=probe.open();storage:load();check(storage:save(changed))
for failure=1,probe.changes do
    state=fixture(active);storage=state.open();storage:load();state.partialAt=failure
    storage:save(changed);state.partialAt=nil
    local restarted=state.open();lib=select(1,restarted:load());check(not restarted.blocked)
    coherent(state,lib.profile.name==changed.profile.name and changed or original)
end

-- Tampered recovery copies/metadata are detected before touching destinations.
check(#recoverySeeds>0)
for _,seed in ipairs(recoverySeeds)do
    state=fixture(seed);local text=state.data[base..'_files_pending.json'];local tx=text and TEST_JSON_DECODE(text)
    if tx then
        local suffix=tx.phase=='committed'and'.pa26-next'or'.pa26-previous';local changedCopy
        for kind,row in pairs(tx.files)do if tx.phase=='committed'or row.had_original then changedCopy=base..'_'..kind..'.json'..suffix;break end end
        if changedCopy then
            state.data[changedCopy]=state.data[changedCopy]..' ';local before=model.copy(state.data)
            storage=state.open();storage:load();check(storage.blocked);check(not storage:save(original))
            for _,kind in ipairs({'binds','notes','settings'})do eq(state.data[base..'_'..kind..'.json'],before[base..'_'..kind..'.json'])end
        end
    end
end
state=fixture(active);state.data[base..'_files_pending.json']=json.encode({format='police-assistant.storage-transaction',schema=1,phase='committed',files={['../../foreign']={had_original=false}}})
storage=state.open();storage:load();check(storage.blocked);coherent(state,original)
local unknown=TEST_JSON_DECODE(legacy);unknown.future_private_data='preserve me'
state=fixture({[base..'_library.json']=json.encode(unknown)});storage=state.open();storage:load();check(storage.blocked)
check(not storage:save(original));eq(TEST_JSON_DECODE(state.data[base..'_library.json']).future_private_data,'preserve me')

-- A transient failure is retryable without restarting or mixing in-memory data.
state=fixture(active);storage=state.open();lib=storage:load();state.failAt=14
local saved=storage:save(changed);if not saved then coherent(state,original);state.failAt=nil;check(storage:save(changed))end
coherent(state,changed)

-- The 0.47.2 migration writes only settings, with the same atomic writer.
local function oldDefaults()
    local lib=model.copy(original)
    local preset=assert(io.open('presets/pa-binds.json','rb'));local text=preset:read('*a');preset:close()
    for _,row in ipairs(TEST_JSON_DECODE(text).bindings)do
        if row.id==3 then lib.bindings[3]=row;break end
    end
    lib.settings.alert_wheel_defaults0472=nil
    lib.settings.wheel_system_groups['procedure-wanted_list']='wanted'
    lib.settings.wheel_car_system_groups['procedure-wanted_list']='wanted'
    lib.settings.wheel_car_system_groups['pa-gps-clear']='wanted'
    lib.alerts.sos_channel='';lib.alerts.shots_channel='/r'
    lib.alerts.sos_template='{local_tag}10-70. Требуется поддержка. 10-20: {area}.'
    lib.alerts.shots_template='{local_tag}Shots fired. По мне открыли огонь. Мой 10-20: {area}.'
    lib.alerts.help_enabled=false;lib.alerts.help_verified=false;lib.alerts.shots_help_enabled=nil
    lib.alerts.help_command='';lib.alerts.help_source=''
    return lib
end
local function splitFiles(lib)
    local result={}
    for k,v in pairs(filesModule.partition(lib))do result[base..'_'..k..'.json']=json.encode(v)end
    return result
end
local old=oldDefaults()
local originalFiles=splitFiles(old)
state=fixture(originalFiles);storage=state.open()
lib,warnings,fresh=storage:load()
eq(#warnings,0);check(not fresh);check(lib.settings.alert_wheel_defaults0472)
local stock=model.alertDefaults()
for _,key in ipairs({'sos_channel','shots_channel','sos_template','shots_template','help_command','help_source','help_enabled','help_verified','shots_help_enabled'})do
    eq(lib.alerts[key],stock[key],key)
end
for _,key in ipairs({'wheel_system_groups','wheel_car_system_groups'})do eq(lib.settings[key]['procedure-wanted_list'],'disabled')end
eq(lib.settings.wheel_car_system_groups['pa-gps-clear'],'wanted','Existing legacy GPS assignment stays valid')
eq(state.data[base..'_binds.json'],originalFiles[base..'_binds.json'])
eq(state.data[base..'_notes.json'],originalFiles[base..'_notes.json'])
check(read(state,'settings').data.settings.alert_wheel_defaults0472)

-- An explicit old wording and an opt-in wheel slot are respected after migration.
lib.alerts=model.copy(old.alerts)
lib.settings.wheel_system_groups['procedure-wanted_list']='wanted'
check(storage:save(lib));state.writes={}
lib=state.open():load()
eq(#state.writes,0);eq(lib.alerts.sos_template,old.alerts.sos_template)
eq(lib.settings.wheel_system_groups['procedure-wanted_list'],'wanted')

old=oldDefaults()
old.alerts.sos_template='Мой запрос поддержки: {area}.';old.alerts.sos_channel='/d'
old.alerts.help_command='/testhelp {area}';old.alerts.help_source='Свой сервер'
old.alerts.help_enabled=true;old.alerts.help_verified=true
old.settings.wheel_system_groups['procedure-wanted_list']='custom'
old.bindings[3].wheel_car_visible=false
state=fixture(splitFiles(old));lib=state.open():load()
eq(lib.alerts.sos_template,old.alerts.sos_template);eq(lib.alerts.sos_channel,'/d')
eq(lib.alerts.shots_template,stock.shots_template)
eq(lib.alerts.help_command,old.alerts.help_command);check(lib.alerts.help_enabled and not lib.alerts.shots_help_enabled)
eq(lib.settings.wheel_system_groups['procedure-wanted_list'],'custom')
eq(lib.settings.wheel_car_system_groups['procedure-wanted_list'],'wanted')
check(not lib.bindings[3].wheel_car_visible)

state=fixture(originalFiles);state.failPath=base..'_settings.json.tmp'
lib,warnings=state.open():load()
check(not lib.settings.alert_wheel_defaults0472);eq(lib.alerts.sos_template,oldDefaults().alerts.sos_template)
check(#warnings>0);eq(state.data[base..'_settings.json'],originalFiles[base..'_settings.json'])
state.failPath=nil
lib=state.open():load();check(lib.settings.alert_wheel_defaults0472)

-- 0.47.3 upgrades the verified RP payload in place and leaves other assignments personal.
local catalog=require 'pa26_author_rp'
local oldRP=model.copy(original)
oldRP.settings.context_rp_defaults0473=nil
oldRP.settings.manual_actions.rules.pt.enabled=true
oldRP.settings.manual_actions.rules.unpt.enabled=true
local presetFile=assert(io.open('presets/pa-binds.json','rb'))
local current=TEST_JSON_DECODE(presetFile:read('*a'));presetFile:close()
oldRP.bindings={oldRP.bindings[1]};oldRP.next_id=100
oldRP.wheel={0,0,0,0,0,0};oldRP.settings.wheel_car_classic={0,0,0,0,0,0}
for _,b in ipairs(current.bindings)do
    local stock=catalog.previous0472[b.author_ref]
    if stock then
        local row=model.copy(b)
        row.script=stock.script;row.rp_context=model.copy(stock.rp_context)
        if row.id==53 then row.wheel_car_extra_groups={'custom'}end
        oldRP.bindings[#oldRP.bindings+1]=row
    end
end
local personal=model.copy(model.find(oldRP,50))
personal.id=90;personal.author_ref=nil
oldRP.bindings[#oldRP.bindings+1]=personal
model.find(oldRP,3).favorite=false
model.find(oldRP,44).wheel_car_group='service'
local oldSplit=splitFiles(oldRP)
state=fixture(oldSplit);storage=state.open();lib,warnings=storage:load()
check(lib.settings.context_rp_defaults0473);eq(#warnings,0)
for _,head in ipairs({'pt','unpt'})do
    local rule=lib.settings.manual_actions.rules[head]
    check(not rule.enabled);eq(rule.rp,oldRP.settings.manual_actions.rules[head].rp)
    rule.enabled=true
end
for _,id in ipairs({3,44,50,53})do
    local updated=assert(model.find(lib,id))
    local stock=catalog.bindings[tostring(id)]
    eq(updated.script,stock.script)
    if stock.rp_context then
        eq(updated.rp_context.stance,'foot_car');eq(updated.rp_context.foot_script,stock.rp_context.foot_script)
    else eq(updated.rp_context,nil)end
end
eq(#model.find(lib,53).wheel_car_extra_groups,0)
eq(model.find(lib,44).wheel_car_group,'service')
check(not model.find(lib,3).favorite)
eq(model.find(lib,90).script,personal.script)
eq(state.data[base..'_notes.json'],oldSplit[base..'_notes.json'])
check(storage:save(lib));state.writes={}
lib=state.open():load();eq(#state.writes,0)
check(lib.settings.manual_actions.rules.pt.enabled and lib.settings.manual_actions.rules.unpt.enabled)

local edited=model.copy(oldRP)
edited.settings.manual_actions.rules.pt.rp='/me отредактировал свой шаблон.'
edited.settings.manual_actions.rules.unpt.prefer_bind=true
model.find(edited,50).script='/me моя отыгровка.\n/pt {select_id}'
model.find(edited,3).rp_context={checkpoints={{before=1,prompt='Личная проверка'}}}
model.find(edited,53).wheel_car_extra_groups={'leadership'}
state=fixture(splitFiles(edited));lib=state.open():load()
check(lib.settings.context_rp_defaults0473)
eq(lib.settings.manual_actions.rules.pt.rp,edited.settings.manual_actions.rules.pt.rp)
check(lib.settings.manual_actions.rules.pt.enabled and lib.settings.manual_actions.rules.unpt.enabled)
eq(model.find(lib,50).script,model.find(edited,50).script)
eq(model.find(lib,3).rp_context.checkpoints[1].prompt,'Личная проверка')
eq(model.find(lib,53).wheel_car_extra_groups[1],'leadership')

state=fixture(oldSplit);state.failPath=base..'_settings.json.tmp'
lib,warnings=state.open():load();check(#warnings>0)
check(not lib.settings.context_rp_defaults0473);eq(model.find(lib,50).script,model.find(oldRP,50).script)
eq(state.data[base..'_binds.json'],oldSplit[base..'_binds.json'])
eq(state.data[base..'_settings.json'],oldSplit[base..'_settings.json'])
state.failPath=nil
lib=state.open():load();check(lib.settings.context_rp_defaults0473)
eq(model.find(lib,50).script,'/pt {select_id}')

-- The .47.4 migration uses .47.3 official values, including the separate car
-- assignments, and commits with the same split-file transaction.
local function publicPreset(kind)
    local f=assert(io.open('presets/pa-'..kind..'.json','rb'))
    local bytes=f:read('*a');f:close();return json.decode(bytes)
end
local official=assert(filesModule.combine({
    binds=publicPreset('binds'),settings=publicPreset('settings').settings,notes=filesModule.partition(original).notes},cfg))
local oldService=model.copy(official)
oldService.profile.name=original.profile.name
oldService.settings.service_rp_defaults0474=nil
oldService.settings.manual_actions.rules.bodycamera=nil
oldService.settings.wheel_names.wanted='Розыск и база КПК'
for key,value in pairs(catalog.carWheel0474.previous)do oldService.settings[key]=model.copy(value)end
for _,row in ipairs(oldService.bindings)do
    local placement=catalog.carWheel0474.assignments[row.author_ref]
    row.wheel_car_visible=placement[2];row.wheel_car_group=placement[3];row.wheel_car_extra_groups=model.copy(placement[4])
    local old=catalog.previous0473[row.author_ref]
    if old then
        if old.script then row.script=old.script;row.rp_context=model.copy(old.rp_context)end
        if old.name then row.name=old.name end
    end
end
for key,values in pairs(catalog.procedureDefaults0474)do oldService.procedures[key]=values[1]end
for key,values in pairs(catalog.dispatchDefaults0474)do oldService.vehicle.copilot.templates[key]=values[1]end
local legacyService=splitFiles(oldService)
state=fixture(legacyService);storage=state.open();lib,warnings=storage:load()
eq(#warnings,0);check(lib.settings.service_rp_defaults0474)
eq(lib.settings.wheel_names.wanted,'Розыск и планшет');eq(lib.settings.wheel_car_profile,'seven')
eq(lib.settings.wheel_car_names.frisk,'Саспект')
local equal=require('pa26_author_presets').equal
check(equal(lib.settings.wheel_car_order.frisk,official.settings.wheel_car_order.frisk))
for _,id in ipairs(catalog.carWheel0474.suspects)do
    local b=model.find(lib,id);check(b.wheel_car_visible);eq(b.wheel_car_group,'frisk')
    local prior=model.find(oldService,id);eq(b.wheel_visible,prior.wheel_visible);eq(b.wheel_group,prior.wheel_group)
end
for _,id in ipairs({17,29,36,39,70,86})do
    local row,expected=model.find(lib,id),model.find(official,id)
    eq(row.script,expected.script);eq(row.name,expected.name);check(equal(row.rp_context,expected.rp_context))
end
eq(lib.profile.name,original.profile.name)
eq(state.data[base..'_notes.json'],legacyService[base..'_notes.json'])
check(lib.settings.manual_actions.rules.bodycamera.enabled)
lib.settings.manual_actions.rules.bodycamera.enabled=false
lib.procedures.clear_chain_rp=oldService.procedures.clear_chain_rp
check(storage:save(lib));state.writes={}
lib=state.open():load();eq(#state.writes,0)
check(not lib.settings.manual_actions.rules.bodycamera.enabled);eq(lib.procedures.clear_chain_rp,oldService.procedures.clear_chain_rp)

for _,edit in ipairs({'name','assignment','custombind'})do
    local customized=model.copy(oldService)
    customized.procedures.wanted_foot_intro_rp='/me личная отыгровка.'
    customized.vehicle.copilot.templates.dispatch_911_foot_rp='/me лично принял вызов.'
    model.find(customized,29).script='/me личный фоторобот.'
    if edit=='name'then customized.settings.wheel_car_names.citizen='Своё имя'
    elseif edit=='assignment'then model.find(customized,25).wheel_car_group='wanted'
    else
        local b=model.newBinding(customized.next_id);customized.next_id=customized.next_id+1
        b.wheel_car_visible=true;b.wheel_car_group='custom';customized.bindings[#customized.bindings+1]=b
    end
    state=fixture(splitFiles(customized));lib,warnings=state.open():load()
    eq(#warnings,0);check(lib.settings.service_rp_defaults0474)
    eq(lib.settings.wheel_car_profile,'extended')
    check(equal(lib.settings.wheel_car_order,customized.settings.wheel_car_order))
    check(equal(lib.settings.wheel_car_names,customized.settings.wheel_car_names))
    eq(model.find(lib,25).wheel_car_group,model.find(customized,25).wheel_car_group)
    eq(model.find(lib,29).script,'/me личный фоторобот.')
    eq(lib.procedures.wanted_foot_intro_rp,customized.procedures.wanted_foot_intro_rp)
    eq(lib.vehicle.copilot.templates.dispatch_911_foot_rp,customized.vehicle.copilot.templates.dispatch_911_foot_rp)
end
state=fixture(legacyService);state.failPath=base..'_settings.json.tmp'
lib,warnings=state.open():load();check(#warnings>0);check(not lib.settings.service_rp_defaults0474)
for _,kind in ipairs({'binds','settings','notes'})do
    local file=base..'_'..kind..'.json';eq(state.data[file],legacyService[file])
end
