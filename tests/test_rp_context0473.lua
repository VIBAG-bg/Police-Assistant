local model=require 'pa26_bindings'
local core=require 'pa26_core'
local rc=require 'pa26_rp_context'
local binder=require 'pa26_binder'
local wheel=require 'pa26_wheel'
local fixture=require 'support.fixture'
local function read(path)
    local f=assert(io.open(path,'rb'));local text=f:read('*a');f:close()
    return TEST_JSON_DECODE(text)
end

check(rc.validate({stance='foot_car',foot_script=string.rep('x',16384)}))
check(rc.validate({foot_script='/me строка.\r\n@wait(1000)\t'}))
for _,bad in ipairs({string.rep('x',16385),'bad\0data','bad\2data','bad\255data',true})do
    check(not rc.validate({stance='foot_car',foot_script=bad}))
end
check(not rc.validate({stance='foot'}))
local b=model.newBinding(9)
b.script='/wanted';b.target_required=false;b.rp_context={stance='foot_car',foot_script='/me проверил {select_name}.'}
eq(assert(rc.resolve(b,{inVehicle=false})).script,b.rp_context.foot_script)
eq(assert(rc.resolve(b,{inVehicle=true})),b)
eq(assert(rc.resolve(b,{inVehicle=false,wheelScope='car'})),b)
eq(assert(rc.resolve(b,{inVehicle=true,wheelScope='foot'})).script,b.rp_context.foot_script)
check(binder.requirements(rc.stanceBinding(b,{inVehicle=false})).target)
check(not binder.requirements(rc.stanceBinding(b,{inVehicle=true})).target)
b.rp_context.foot_script=b.rp_context.foot_script..' {param1}'
check(rc.usesScriptToken(b,'{param1}'))
local selection=model.defaults(core.defaults())
selection.bindings={b};b.wheel_visible=true;b.wheel_car_visible=true
check(wheel.build(selection,0,false,{inVehicle=false}).byId[b.id].needsTarget)
check(not wheel.build(selection,0,false,{inVehicle=true}).byId[b.id].needsTarget)
b.rp_context.foot_script=''
eq(assert(rc.resolve(b,{inVehicle=false})),b)

local cfg=core.defaults()
local lib=model.defaults(cfg)
local preset=read('presets/pa-binds.json')
lib.bindings=preset.bindings;lib.next_id=preset.next_id;lib.wheel=preset.wheel
local settings=read('presets/pa-settings.json').settings.data
lib.settings=settings.settings;lib.settings.wheel_car_classic=preset.wheel_car_classic
lib=assert(model.validate(lib,cfg))
local expected={
    [3]={'служебный планшет','бортовой компьютер','/wanted','достал','достала','активировал','активировала'},
    [44]={'служебном планшете','бортовом компьютере','/clear 37','открыл','открыла','открыл','открыла'},
    [53]={'служебный планшет','бортовой компьютер','/mark ','передал','передала','передал','передала'},
}
local ctx={target={id=37,ped=2,name='Demo_Player'},values={select_name='Demo Player',select_id='37',department='LSPS'},
    session='test',now=1000,demo=false,icIdentity=true}
for _,inCar in ipairs({false,true})do
    local scope=inCar and 'car'or 'foot'
    local built=wheel.build(lib,0,true,{inVehicle=inCar})
    local counted={}
    for _,category in ipairs(built.categories)do for _,entry in ipairs(category.items)do
        if entry.binding then counted[entry.id]=(counted[entry.id]or 0)+1 end
    end end
    for id,row in pairs(expected)do
        eq(counted[id],1,'Author bind '..id..' occurs once in '..scope)
        local binding=assert(model.find(lib,id))
        eq(binding.rp_context.stance,'foot_car')
        for num,gender in ipairs({'male','female'})do
            ctx.gender=gender
            for _,department in ipairs({'LSPS',''})do
                ctx.values.department=department
                local item=assert(rc.resolve(binding,{inVehicle=inCar,wheelScope=scope}))
                local plan=assert(binder.compile(item,ctx,{},codec))
                local text=table.concat(plan.lines,' ')
                check(text:find(row[inCar and 2 or 1]..(department~=''and(' '..department)or''),1,true),text)
                check(plan.lines[1]:find(' '..row[(inCar and 5 or 3)+num]..' ',1,true),plan.lines[1])
                check(plan.lines[#plan.lines]:find(row[3],1,true)==1)
                check(not text:find('  ',1,true),text)
                check(not text:find(' %.%s')and not text:find(' %.$'),text)
                for _,wire in ipairs(plan.wire)do check(#wire<=core.WIRE_LIMIT)end
            end
        end
    end
    eq(counted[50],1)
    local pursuit=assert(model.find(lib,50))
    eq(pursuit.rp_context,nil);eq(pursuit.script,'/pt {select_id}')
    local plan=assert(binder.compile(pursuit,ctx,{},codec))
    eq(#plan.steps,1);eq(#plan.lines,1);eq(plan.lines[1],'/pt 37')
    check(not built.bySystem['procedure-wanted_list'])
end
check(model.find(lib,44).rp_context.identity,'Existing /clear RP identity checkpoint is retained')
eq(model.find(lib,40).script,read('docs/qa/0.45.1/AUTHOR_ORACLE.json').source['40'].scripts[1])

-- Exercise the same context capture and stale-plan guard used by the real menu and wheel.
for _,fromWheel in ipairs({false,true})do
    local seed=model.copy(lib)
    local test=model.find(seed,3);test.skip_confirmation=false
    seed.profile.department='LSPS'
    local s=fixture({library=seed,categoryWheel=true,demo=false})
    s.vehicle=not fromWheel;s.step()
    if s.frames[1].condition()then s.commands.pa26();s.step()end
    if fromWheel then
        check(s.runtime.env.startWheelBinding({binding=test,category='wanted'}))
        eq(s.workspace.pending.wheelScope,'foot')
    else check(s.workspace:request({kind='prepare',id=3,args={},start=true,returnTo='binds'}))end
    s.step(120);s.step(120)
    local plan=assert(s.workspace.studio.confirmPlan)
    eq(plan.bindingContext.stanceContext,true);eq(plan.bindingContext.inVehicle,not fromWheel)
    check(plan.lines[1]:find(fromWheel and 'служебный планшет LSPS'or 'бортовой компьютер LSPS',1,true))
    eq(#s.sent,0)
    s.vehicle=fromWheel;s.step(200)
    local ok,why=s.workspace.executor:start(plan,false,s.workspace.cfg.main.interval_ms)
    check(not ok);check(why:find('Контекст RP изменился',1,true),why)
    eq(#s.sent,0);check(not s.hasLog('Ошибка интерфейса'));eq(s.invalidIOReads,0)
    onScriptTerminate(s.script)
end

-- The editor preserves both drafts and the launcher option.
local edited=model.newBinding(14);local labels={}
local editor={settingsHeading=function()end,choice=function()return 'off',false end,
    check=function(_,label)labels[label]=true;return label:find('##rp-stance',1,true)~=nil,true end,
    field=function(_,label,_,value)labels[label]=true;return label:find('##rp-foot',1,true)and '/me планшет.'or value,true end,
    button=function()return false end}
require('pa26_rp_context_ui').draw(editor,{text=function()end},edited)
check(labels['Отдельный текст пешком (планшет / бортовой ПК)##rp-stance'])
check(labels['Текст пешком (колесо ПЕШКОМ) · те же переменные##rp-foot'])
eq(edited.rp_context.stance,'foot_car');eq(edited.rp_context.foot_script,'/me планшет.')
