local core=require 'pa26_core'
local model=require 'pa26_bindings'
local alerts=require 'pa26_alerts'

-- The real shot callback opens one preview. Identical frames do not encode it again.
local state={session='game',ped=1,localId=1,alive=true,focused=true,paused=false,blocked=false,
    demo=false,window=false,health=75,area='Ganton',map_square='S-19',global_tag='',
    rpText=require('pa26_rp_settings').defaults(),map_grid={}}
local cfg=model.alertDefaults()
cfg.shots_template='{global_tag}Shots fired! {area} ({map_square}).'
local revision,now,prepared,encoded=1,1000,0,0
local prepare=alerts.prepare
alerts.prepare=function(...)prepared=prepared+1;return prepare(...)end
local countedCodec={encode=function(text)encoded=encoded+1;return codec.encode(text)end,decode=codec.decode}
local a=alerts.new({settings=function()return cfg end,revision=function()return revision end,codec=countedCodec})
local function tick(dt)now=now+(dt or 16);a:tick(state,now,{})end
tick()
check(a:takeDamage(37,5,31,3));tick()
local token=assert(a.pending).token
local initial=encoded
eq(prepared,1)
for _=1,120 do tick()end
eq(prepared,1);eq(encoded,initial);eq(a.pending.token,token)
state.busy='scenario';tick()
eq(prepared,1);check(a.pending.token~=token,'Busy changes still require a fresh acknowledgement')
state.busy=nil;state.area='Idlewood';tick()
eq(prepared,2);check(a.pending.plan.lines[1]:find('Idlewood',1,true))
state.map_square='S-20';tick()
eq(prepared,3);check(a.pending.plan.lines[1]:find('S-20',1,true))
cfg=model.copy(cfg);cfg.shots_template='Проверка: {map_square}.';revision=revision+1;tick()
eq(prepared,4)
local plan=model.copy(a.pending.plan)
a:onExecution('sent_line',{plan=plan,index=plan.alert.helpStartIndex,session=state.session,demo=false})
tick()
eq(prepared,5);check(a.pending.plan.alert.helpSuppressed)
for _=1,120 do tick()end
eq(prepared,5)
plan=model.copy(a.pending.plan)
check(a:validPlan(plan));eq(prepared,6)
state.map_square='R-20'
check(not a:validPlan(plan),'Send guard must rebuild despite a matching passive cache');eq(prepared,7)
a:decide(false)
a.lastHelpMark.at=now-599900
a.cooldowns.shots=nil
a:request('shots');tick()
check(a.pending.plan.alert.helpSuppressed);eq(prepared,8)
tick(100)
check(a.pending.plan.alert.includeHelp);eq(prepared,9)
a:decide(false)
state.health=25;a:request('code0');tick()
check(a.pending);eq(prepared,10)
state.health=10;tick()
eq(prepared,10,'Health can move inside the same CODE 0 threshold')
state.health=26;tick()
eq(prepared,11);eq(a.pending,nil)
alerts.prepare=prepare

-- Passive polling reuses the combat plan even with fresh observation tables.
-- Scene changes, voluntary acceptance and line delivery still validate the text.
local c,_,scene=require('support.copilot_fixture')()
scene.cfg.copilot.templates.combat='CODE 0. {area} ({map_square}).'
local revision=1
c.env.revision=function()return revision end
local prepareCopilot,equal=c.prepare,c.env.equal
local calls,compares=0,0
c.prepare=function(self,action,...)
    if action=='combat'then calls=calls+1 end
    return prepareCopilot(self,action,...)
end
c.env.equal=function(...)compares=compares+1;return equal(...)end
c:damage(37,24,scene.now);scene.tick(16)
local combat=assert(scene.has('combat'))
eq(calls,1);eq(compares,0)
for _=1,120 do
    scene.tick(16)
    eq(c:candidates()[1].token,combat.token)
end
eq(calls,1);eq(compares,0)
scene.state.map_square='J-7';scene.tick(16)
eq(calls,2);eq(scene.has('combat'),nil)
check(not c:accept(combat));eq(calls,3)
c:offer('combat')
combat=assert(scene.has('combat'))
check(c:accept(combat));eq(calls,5)
scene.tick(16);eq(calls,6)
local queued=assert(scene.plans[#scene.plans])
check(c:validPlan(queued));eq(calls,7)
c.state.area='Battery Point'
check(not c:validPlan(queued));eq(calls,8)
c:cancel()
c:offer('combat')
combat=assert(scene.has('combat'))
scene.cfg=model.copy(scene.cfg);scene.cfg.copilot.templates.combat='CODE 0. Изменённый доклад.';revision=revision+1
eq(#c:candidates(),0);check(not c:accept(combat))
eq(calls,9,'Changed config rejects the old offer before any send')

-- Exercise the real MoonLoader callbacks with deterministic GTA observations.
local fixture=require 'support.fixture'
local function game()
    local f=fixture({demo=false,nearby=false})
    f.step()
    if f.frames[1].condition()then f.commands.pa26()end
    f.step()
    return f
end
local function aim(f)f.down[0x02]=true;f.step(16);f.step(150)end
for _,source in ipairs({'firing','damage'})do
    local f=game();f.aimed=false
    if source=='firing'then f.down[0x01]=true else f.events.onSendTakeDamage(38,5,31,3)end
    local reads=f.poolReads
    aim(f);f.step(300);eq(f.poolReads,reads,'Fallback is paused during '..source);eq(f.workspace.selectedTarget,nil)
    f.aimed=true;f.step(16)
    eq(f.poolReads,reads);eq(f.workspace.selectedTarget.id,37,'Native lock remains usable during '..source)
    eq(#f.sent,0);onScriptTerminate(f.script)
end
local f=game();f.aimed=false
local damageAt=f.now;f.events.onSendTakeDamage(38,5,31,3)
local reads=f.poolReads
aim(f)
f.step(damageAt+1499-f.now);eq(f.poolReads,reads)
f.step(1);eq(f.poolReads,reads+1);eq(f.workspace.selectedTarget.id,37)
onScriptTerminate(f.script)

f=game();f.aimed=false;f.clear=false;f.actors={};f.pool={1}
for i=1,8 do
    local ped=98+i;f.pool[#f.pool+1]=ped
    f.actors[ped]={id=36+i,name='Actor'..i,x=i,y=5,z=0,sx=640+i,sy=360,vehicle=true}
end
local width,height=f.io.DisplaySize.x,f.io.DisplaySize.y
for i,ped in ipairs(f.pool)do if i>1 then f.actors[ped].sx=width*.5+i;f.actors[ped].sy=height*.5 end end
f.actors[104].x=55         -- Outside the configured distance.
f.actors[105].sx=width-1   -- On screen but outside the crosshair radius.
f.actors[106].onScreen=false
local projections={}
local project,trace=convert3DCoordsToScreenEx,processLineOfSight
convert3DCoordsToScreenEx=function(x,...)
    check(x~=55 and x~=8,'Range and on-screen checks precede projection')
    projections[x]=true
    return project(x,...)
end
processLineOfSight=function(cx,cy,cz,x,...)
    check(projections[x]==true and x<=3,'Only shortlisted projected targets get a physics raycast')
    return trace(cx,cy,cz,x,...)
end
reads=f.poolReads
aim(f);eq(f.poolReads,reads+1);eq(f.transparentReads,12);eq(f.workspace.selectedTarget,nil)
check(projections[7],'Projected off-crosshair candidates are discarded before LOS')
f.step(599);eq(f.poolReads,reads+1)
f.step(1);eq(f.poolReads,reads+2);eq(f.transparentReads,24)
-- A failed native lock can spend part of the shared budget. An unchecked
-- in-vehicle rival near the crosshair still prevents an ambiguous selection.
f.aimed=true;f.aimedPed=105
processLineOfSight=function(cx,cy,cz,x,y,z,...)
    local hit=trace(cx,cy,cz,x,y,z,...)
    if x==1 and math.abs(z-.05)<.001 then return false end
    return hit
end
f.step(600);eq(f.poolReads,reads+3);eq(f.transparentReads,36)
eq(f.workspace.selectedTarget,nil,'An unchecked rival must not be treated as hidden')
onScriptTerminate(f.script)

-- Profiling stays inert when disabled and logs only aggregate timings.
local logs,clockReads={},0
local perf=require('pa26_chat_perf').new(function()clockReads=clockReads+1;return clockReads*.75 end,
    function(message)logs[#logs+1]=message end)
for _,name in ipairs({'alertsTick','copilotTick','aimTick','hudDraw'})do
    local wrapped=perf:wrap(name,function(x)return x end)
    eq(wrapped(42),42);eq(clockReads,0)
    perf:setEnabled(true)
    eq(wrapped(99),99)
    perf:setEnabled(false)
    check(logs[#logs]:find(name,1,true) and logs[#logs]:find('max_ms=0.7500',1,true))
    clockReads=0
end
