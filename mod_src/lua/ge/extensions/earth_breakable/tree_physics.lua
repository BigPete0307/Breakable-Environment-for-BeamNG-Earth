-- Bounded pool of local JBeam props. Nothing here writes velocity to the car.
-- Tree impacts, root breakage and secondary collisions are resolved by BeamNG.
local M={}
local model='eb_tree_prop'
local owned={}
local types={
  light={mass=72,r=.115,h=3.25},
  pole={mass=48.6,r=.115,h=9.0},
  medium={mass=480,r=.24,h=5.1},
  heavy={mass=5200,r=.445,h=12.5},
  giant={mass=6000,r=.56,h=7,fixed=true}
}

-- Reusable scratch objects (zero per-frame userdata allocations)
local _vRayP,_vRayD
local _rankList={}

local function ensureScratch()
  if not _vRayP and vec3 then
    _vRayP=vec3(0,0,0)
    _vRayD=vec3(0,0,-1)
  end
end

local function msg(level,text)
  if log then log(level,'earth_breakable_physics',text) end
end

-- Species-aware structural classification:
-- - Broad giant trees (>= 20m) stay rooted.
-- - Bushes (tro_bush_*, Juniper_bush_*) always use light physics, never 480kg logs.
-- - Palm height includes a long narrow stem and crown. Even the tall
--   fan palms use the medium trunk, with the light body for saplings.
local function sturdiness(shape,group)
  local s=tostring(shape or ''):lower()
  local g=tostring(group or ''):lower()
  if s:find('_bush',1,true) or s:find('bush_',1,true) or s:find('generibush',1,true) then
    return 0 -- force light
  end
  if s:find('_dead',1,true) or s:find('_bare',1,true) or s:find('snag',1,true) then return .85 end
  if s:find('aspen',1,true) or s:find('birch',1,true) or g=='birch' then return .88 end
  if s:find('juniper',1,true) or s:find('olive',1,true) or s:find('cypress',1,true) then return .90 end
  return 1.0
end

local poleProps={
  pole=true,fr_wood_pole=true,eu_wood_pole=true,eu_lamp_concrete=true,
  streetlight=true,streetlight_straight_mast=true,streetlight_double_arm=true,
  streetlight_pedestrian=true,eu_lamp_steel=true,fr_lantern=true,polelamp=true,
  signal=true,signal_left=true,
  rrcross=true,rrcross_eu=true,rrflash=true,rrflash_eu=true,
  rrgate=true,rrgate_l=true,rrgate_eu=true,rrgate_eu_l=true
}
local mediumProps={
  hvpole=true,pole_concrete_recessed=true,streetlight_high_mast=true
}

-- Narrow lower stems in Earth's catalogue, checked against the meshes at
-- bumper/cabin height. Crown height alone makes a 20.2 m forest beech
-- indistinguishable from the much thicker large beech and redwoods.
local narrowStem = {
  tree_aspen_forest_b=true, tree_aspen_small_a=true, tree_aspen_small_c=true,
  tree_beech_forest_a=true, tree_beech_small_c=true, tree_beech_large_c=true,
  tree_oak_dead_b=true, tree_oak_sml_a=true, tree_oak_sml_b=true,
  oak_b=true, oak_c=true, oak_d=true, holm_oak_city_small=true, holm_oak_city_tall=true,
  tree_douglasfir_small_a=true, tree_douglasfir_small_b=true,
  tree_douglasfir_large_b=true, tree_douglasfir_large_c=true, tree_douglasfir_large_d=true,
  pine_radiata_forest=true, pine_radiata_small=true, pine_radiata_weathered=true,
  scots_pine=true, maritime_pine=true, maritime_pine_2=true,
  cypress_tree=true, cork_oak_medium=true, s_poplar_large_02=true, eucalyptus_double=true
}

local function kind(h,shape,group)
  if poleProps[group] then return 'pole' end
  if mediumProps[group] then return 'medium' end
  local k=sturdiness(shape,group)
  if k==0 then return 'light' end
  local name=tostring(shape or ''):lower():match('([^/]+)$') or ''
  name=name:gsub('%.c?dae$','')
  if group=='palm' or name:find('palm',1,true) then
    return h<=6.5 and 'light' or h<=12.5 and 'medium' or 'heavy'
  end
  if narrowStem[name] or name:find('birch',1,true) then
    return h<=6.7 and 'light' or 'medium'
  end
  if h>=20 then return 'giant' end
  local eff=h*k
  return eff<=5.5 and 'light' or eff<=10.5 and 'medium' or 'heavy'
end

function M.dimensions(h,shape,group) return types[kind(h,shape,group)] end

local warmTargets={{'light',2},{'pole',2},{'medium',2},{'heavy',1},{'giant',1}}
local MAX_POOL=8

function M.owns(id)
  if not id then return false end
  if owned[id] then return true end
  local v=be and be:getObjectByID(id)
  return v and v:getJBeamFilename()==model or false
end

local function vehicle(a)
  local v=be:getObjectByID(a.id)
  if v and v:getJBeamFilename()==model then return v end
end

local function park(a)
  local v=vehicle(a)
  if v and a.q then v:setActive(0) end
  a.q=nil;a.view=nil;a.impact=nil;a.fallen=nil;a.wanted=nil;a.shockAt=nil;a.approachPeak=nil;a.cleaved=nil
end

local function remove(a)
  local v=vehicle(a)
  if v and be:getPlayerVehicleID(0)~=a.id then
    v:setActive(0);v:delete()
  end
  owned[a.id]=nil
end

function M.stop(s)
  for _,a in ipairs(s.pool or {}) do
    local ok,err=pcall(remove,a)
    if not ok then msg('W',tostring(err)) end
  end
  s.pool={}
end

local function spawn(s,size,pos)
  local u=types[size]
  local start=os.clock()
  local v=core_vehicles.spawnNewVehicle(model,{autoEnterVehicle=false,cling=false,
    config='vehicles/'..model..'/'..size..'.pc',rot=quat(0,0,0,1),
    pos=vec3(pos.x,pos.y,pos.z-60)})
  if not v then error('Could not create '..size..' trunk') end
  local id=v:getID()
  local a={id=id,size=size,u=u,low={},high={},lowOrd={},highOrd={},available=s.clock+.06}
  owned[id]=true
  s.pool[#s.pool+1]=a
  v.playerUsable=false
  if Sim then
    v:setActive(1)
    v:setPositionRotation(pos.x+12*#s.pool,pos.y,pos.z-60,0,0,0,1)
    a.warming=true;a.available=s.clock+.12
  else v:setActive(0) end
  local nodes=core_vehicle_manager.getVehicleData(id).vdata.nodes
  local weight=0
  for k,p in pairs(nodes)do
    local nm=p.name or ''
    local ring,corner=nm:match('^b(%d+)_(%d+)$')
    if ring then
      local cIdx=tonumber(corner)
      if p.pos.z<.12 then
        a.low[#a.low+1]=k
        if cIdx and cIdx>=0 and cIdx<=3 then a.lowOrd[cIdx+1]=k end
      end
      if p.pos.z>u.h-.1 then
        a.high[#a.high+1]=k
        if cIdx and cIdx>=0 and cIdx<=3 then a.highOrd[cIdx+1]=k end
      end
      weight=weight+p.nodeWeight
    end
  end
  assert(#a.low==4 and #a.high==4 and math.abs(weight-u.mass)<1,'Invalid trunk mass or nodes')
  a.hasBasis=(a.lowOrd[1] and a.lowOrd[2] and a.lowOrd[3] and a.lowOrd[4])~=nil
  a.hasHighBasis=(a.highOrd[1] and a.highOrd[2] and a.highOrd[3] and a.highOrd[4])~=nil
  msg('I',string.format('Ready %d kg, id %d, %.0f ms',weight,id,1000*(os.clock()-start)))
  return a
end

function M.prime(s,pos)
  s.pool=s.pool or {}
  local a=spawn(s,'medium',pos)
  assert(vehicle(a),'Trunk missing after spawn')
  s.spawnAt=s.clock+.35
end

-- Zero-allocation full 6-DOF orthonormal basis + base center directly from the live JBeam nodes.
-- Returns: ok, lx, ly, lz, r00, r10, r20, r01, r11, r21, r02, r12, r22, moved
-- (Columns: X=(r00,r10,r20), Y=(r01,r11,r21), Z=(r02,r12,r22). Identity at spawn!)
local function readPose6DOF(v,a)
  local pos=v:getPosition()
  local px,py,pz=pos.x,pos.y,pos.z
  local lo=a.hasBasis and a.lowOrd or a.low
  local n0=v:getNodePosition(lo[1])
  local n1=v:getNodePosition(lo[2])
  local n2=v:getNodePosition(lo[3])
  local n3=v:getNodePosition(lo[4])
  local lx=px+(n0.x+n1.x+n2.x+n3.x)*.25
  local ly=py+(n0.y+n1.y+n2.y+n3.y)*.25
  local lz=pz+(n0.z+n1.z+n2.z+n3.z)*.25

  local hi=a.hasHighBasis and a.highOrd or a.high
  local h0=v:getNodePosition(hi[1])
  local h1=v:getNodePosition(hi[2])
  local h2=v:getNodePosition(hi[3])
  local h3=v:getNodePosition(hi[4])
  local hx=px+(h0.x+h1.x+h2.x+h3.x)*.25
  local hy=py+(h0.y+h1.y+h2.y+h3.y)*.25
  local hz=pz+(h0.z+h1.z+h2.z+h3.z)*.25

  local zx,zy,zz=hx-lx,hy-ly,hz-lz
  local len=math.sqrt(zx*zx+zy*zy+zz*zz)
  local odx,ody,odz=lx-a.ox,ly-a.oy,lz-a.oz
  local moved=math.sqrt(odx*odx+ody*ody+odz*odz)
  local maxLen=(a.u.h or 7)*1.45+1.5
  if len<.5 or len>maxLen or moved>70 then return false end
  zx,zy,zz=zx/len,zy/len,zz/len

  -- True 6-DOF local X: blend top ring (70%, rigid & untouched by bumper impact)
  -- with bottom ring (30%) to eliminate canopy twist chatter while keeping true roll/yaw!
  local rx,ry,rz
  if a.hasHighBasis and a.hasBasis then
    rx=((h1.x+h2.x)-(h0.x+h3.x))*.7+((n1.x+n2.x)-(n0.x+n3.x))*.3
    ry=((h1.y+h2.y)-(h0.y+h3.y))*.7+((n1.y+n2.y)-(n0.y+n3.y))*.3
    rz=((h1.z+h2.z)-(h0.z+h3.z))*.7+((n1.z+n2.z)-(n0.z+n3.z))*.3
  else
    rx=(n1.x+n2.x)-(n0.x+n3.x)
    ry=(n1.y+n2.y)-(n0.y+n3.y)
    rz=(n1.z+n2.z)-(n0.z+n3.z)
  end
  local rlen2=rx*rx+ry*ry+rz*rz
  if a.hasBasis and rlen2>1e-5 then
    -- Y = normalize(Z x rawX), X = Y x Z (right-handed orthonormal basis, zero gimbal lock!)
    local yx=zy*rz-zz*ry
    local yy=zz*rx-zx*rz
    local yz=zx*ry-zy*rx
    local ylen=math.sqrt(yx*yx+yy*yy+yz*yz)
    if ylen>1e-5 then
      yx,yy,yz=yx/ylen,yy/ylen,yz/ylen
      local xx=yy*zz-yz*zy
      local xy=yz*zx-yx*zz
      local xz=yx*zy-yy*zx
      return true,lx,ly,lz,xx,xy,xz,yx,yy,yz,zx,zy,zz,moved
    end
  end

  -- Fallback for mock_engine (where all 4 ring nodes coincide): pure tilt rotation matching Z
  local lat=math.sqrt(zx*zx+zy*zy)
  if lat<1e-6 then
    return true,lx,ly,lz,1,0,0,0,1,0,0,0,1,moved
  end
  local dx,dy=zx/lat,zy/lat
  local c,sn=zz,lat
  local omc=1-c
  return true,lx,ly,lz,
    1-omc*dx*dx,-omc*dx*dy,-sn*dx,
    -omc*dx*dy,1-omc*dy*dy,-sn*dy,
    zx,zy,zz,moved
end

local function arm(a,q,clock)
  local v=vehicle(a)
  if not v then return end
  ensureScratch()
  local base=q.z
  if _vRayP then
    _vRayP:set(q.x,q.y,q.z+1.6)
    local hit=castRayStatic(_vRayP,_vRayD,3.2)
    if hit and hit>0 and hit<3.19 then base=q.z+1.6-hit end
  else
    local hit=castRayStatic(vec3(q.x,q.y,q.z+1.6),vec3(0,0,-1),3.2)
    if hit and hit>0 and hit<3.19 then base=q.z+1.6-hit end
  end
  local r=a.u.r*(1-.25*.09/a.u.h)
  v:setActive(1)
  v.playerUsable=false
  local z=base+math.max(.115,.6*r)
  v:setPositionRotation(q.x-r,q.y-r,z,0,0,0,1)
  a.q=q;a.ox=q.x;a.oy=q.y;a.oz=z;a.start=clock;a.next=clock
  a.lastLowX=q.x;a.lastLowY=q.y;a.lastLowZ=z
  a.wanted=true;a.i=q.i;a.shockAt=nil
end

local function same(a,q)
  return a.q and a.q.tile==q.tile and a.i==q.i
end

function M.covered(s,q)
  local pool=s.pool
  for i=1,#pool do if same(pool[i],q) then return true end end
  return M.fallen(s,q)
end

function M.fallen(s,q)
  local fx=s.effects
  for i=1,#fx do
    local a=fx[i]
    if a.tile==q.tile and a.i==q.i and a.physical then return true end
  end
end

local MAX_CANDS=14
local function rank(s,tiles,t,p)
  local list=_rankList
  local count=0
  local vx,vy=t.velocity.x,t.velocity.y
  local speed=math.sqrt(vx*vx+vy*vy)
  local fx,fy=p.fx,p.fy
  if speed>1 then fx,fy=vx/speed,vy/speed end
  local reach=math.min(52,p.length+math.max(12,speed*1.12))
  local pathReach=math.max(15,speed*.9)
  local targets=s.targets
  local nTargets=#targets
  for i=1,nTargets do
    local q=targets[i]
    local qt=q.tile
    if (q.tree or q.pole) and tiles[qt.id]==qt and qt.made[q.i] and not qt.solid[q.i]
       and not qt.moved and not qt.drop and not qt.flush and not qt.ghost then
      local dx,dy=q.x-p.x,q.y-p.y
      local forward=dx*fx+dy*fy
      local side=math.abs(dx*fy-dy*fx)
      local d2=dx*dx+dy*dy
      if ((forward>=-p.length-1 and forward<=reach and side<=p.width+.68+math.min(1.85,math.max(0,forward)*.095))
           or (side<p.width+1.7 and d2<(p.length+4)^2))
        and math.abs(q.z-(p.z-p.up))<1.65+math.sqrt(d2)*.55 and not M.fallen(s,q) then
        local score=math.sqrt(d2)+math.max(0,side-p.width-.15)*7+(forward < -p.length and 40 or 0)
        local inPath=forward>0 and forward<=pathReach and side<p.width+q.radius+.65
        if forward>0 and side<p.width+q.radius then score=score-18 end
        if count<MAX_CANDS or score<list[count].score then
          local shape=qt.madeShape and qt.madeShape[q.i]
          q.score=score
          q.inPath=inPath
          local sz=kind(q.actualH or q.h,shape,q.group)
          q.size=sz
          local physR=math.max(q.radius or .25,(types[sz] and types[sz].r or .25)*1.45)
          q.overlap=math.abs(dx*p.fx+dy*p.fy)<p.length+physR+.40
            and math.abs(dx*p.fy-dy*p.fx)<p.width+physR+.40
          q.arm=nil
          local pos=count<MAX_CANDS and (count+1) or MAX_CANDS
          if count<MAX_CANDS then count=count+1 end
          while pos>1 and list[pos-1].score>score do
            list[pos]=list[pos-1]
            pos=pos-1
          end
          list[pos]=q
        end
      end
    end
  end
  for i=count+1,#list do list[i]=nil end
  return list,count,speed,fx,fy
end

local function plan(s,tiles,t,p)
  local list,count,speed,fx,fy=rank(s,tiles,t,p)
  local pool=s.pool
  local needed,counts={},{}
  for i=1,#pool do
    local a=pool[i]
    a.wanted=a.impact~=nil
    counts[a.size]=(counts[a.size] or 0)+1
  end

  for i=1,count do
    local q=list[i]
    local size=q.size
    local found
    for j=1,#pool do if same(pool[j],q) then found=pool[j];break end end
    if found and (q.overlap or (needed[size] or 0)<(counts[size] or 0)) then
      found.wanted=true;needed[size]=(needed[size] or 0)+1
    elseif not found and not q.overlap then
      if (needed[size] or 0)<(counts[size] or 0) then
        local busyImpact
        local hasFree=false
        for j=1,#pool do
          local a=pool[j]
          if a.size==size then
            if not a.impact then hasFree=true;break
            elseif not busyImpact or a.impact<busyImpact.impact then busyImpact=a end
          end
        end
        if hasFree then
          needed[size]=(needed[size] or 0)+1
          q.arm=true
        elseif busyImpact and q.inPath then
          local age=s.clock-busyImpact.impact
          local relFwd=(busyImpact.ox-p.x)*fx+(busyImpact.oy-p.y)*fy
          local lowD2=(busyImpact.lastLowX-p.x)^2+(busyImpact.lastLowY-p.y)^2
          local minAge=busyImpact.size=='heavy' and .48 or busyImpact.size=='medium' and .18 or .12
          if (age>=minAge and relFwd<.35) or (age>=minAge+.16 and lowD2>(p.length+1.2)^2) then
            busyImpact.wanted=false
            needed[size]=(needed[size] or 0)+1
            q.arm=true
          end
        end
      end
    end
  end

  for i=1,#pool do
    local a=pool[i]
    if a.q and not a.wanted then park(a) end
  end
  for i=1,count do
    local q=list[i]
    if q.arm then
      q.arm=nil
      for j=1,#pool do
        local a=pool[j]
        if a.size==q.size and not a.q and s.clock>=a.available then
          arm(a,q,s.clock);break
        end
      end
    end
  end

  if speed>.25 or t.speed>.35 then
    s.spawnAt=s.clock+.65
  elseif #pool<MAX_POOL and s.clock>=s.spawnAt then
    for i=1,#warmTargets do
      local size,wantN=warmTargets[i][1],warmTargets[i][2]
      if (counts[size] or 0)<wantN then
        s.spawnAt=s.clock+.25
        spawn(s,size,t.pos)
        break
      end
    end
  end
end

-- Live onPreRender 6-DOF visual sync: reads exact interpolated render-frame JBeam node
-- positions right before GPU draw, eliminating 1-frame lag behind the car & camera!
function M.syncVisuals(s,tiles,follow6DOF,dtVis)
  local pool=s.pool
  if not pool then return end
  for i=1,#pool do
    local a=pool[i]
    if a.q and a.impact and not a.u.fixed then
      local v=vehicle(a)
      if v then
        local ok,lx,ly,lz,r00,r10,r20,r01,r11,r21,r02,r12,r22,moved=readPose6DOF(v,a)
        if ok then
          a.lastLowX,a.lastLowY,a.lastLowZ=lx,ly,lz
          follow6DOF(s,tiles,a,lx,ly,lz,r00,r10,r20,r01,r11,r21,r02,r12,r22,moved,dtVis)
        end
      end
    end
  end
end

function M.update(s,tiles,t,p,follow6DOF,onShock,doVisuals,timberBonus,onGiantCleave)
  s.pool=s.pool or {}
  local pool=s.pool
  local armed=0
  local timber=tonumber(timberBonus) or 0
  for i=#pool,1,-1 do
    local a=pool[i]
    local v=vehicle(a)
    if not v then
      owned[a.id]=nil;table.remove(pool,i)
    elseif a.warming then
      if s.clock>=a.available then
        v:setActive(0);a.warming=nil
      end
    elseif a.q then
      local q=a.q
      local qt=q.tile
      local d2=(p.x-q.x)^2+(p.y-q.y)^2
      if tiles[qt.id]~=qt or qt.drop or qt.moved or qt.flush or qt.ghost
        or qt.solid[q.i] or not qt.made[q.i] or d2>75^2 or math.abs(p.z-q.z)>40 then
        park(a)
      else
        armed=armed+1
        if a.u.fixed then
          local hitRange=p.length+a.u.r+1.1
          if d2<=hitRange*hitRange then
            a.approachPeak=math.max(a.approachPeak or 0,t.speed)
            local cleaveSpd=timber>=.95 and 14.5 or 17.5
            if timber>=.80 and onGiantCleave and a.approachPeak>=cleaveSpd then
              local qRef=q
              local spd=a.approachPeak
              park(a)
              onGiantCleave(s,qRef,t,p,spd,timber)
            elseif onShock and s.clock>=(a.shockAt or 0) and a.approachPeak>=5.5 and (a.approachPeak-t.speed)>=2.5 then
              a.shockAt=s.clock+1.5
              onShock(s,q,p,a.approachPeak)
              a.approachPeak=t.speed
            end
          else
            a.approachPeak=nil
          end
        elseif s.clock>a.start and (a.impact or d2<=144 or s.clock>=a.next) then
          local ok,lx,ly,lz,r00,r10,r20,r01,r11,r21,r02,r12,r22,moved=readPose6DOF(v,a)
          if not ok then
            park(a)
          else
            a.lastLowX,a.lastLowY,a.lastLowZ=lx,ly,lz
            -- Timber Harvester / Apocalypse Dozer: cleave heavy 5200 kg trunks cleanly on contact!
            if timber>=.75 and not a.cleaved and a.size=='heavy' then
              local hitRange=p.length+a.u.r+.95
              if d2<=hitRange*hitRange then
                a.approachPeak=math.max(a.approachPeak or 0,t.speed)
                if a.approachPeak>=7.5 then
                  local vx,vy=t.velocity.x,t.velocity.y
                  local spd=math.sqrt(vx*vx+vy*vy)
                  if spd>1 then
                    local dx,dy=vx/spd,vy/spd
                    if (q.x-p.x)*dx+(q.y-p.y)*dy>0 then
                      a.cleaved=true
                      local kick=math.min(14,a.approachPeak*.75*timber)
                      pcall(function()
                        local ref=v:getRefNodeId()
                        if ref then v:applyClusterVelocityScaleAdd(ref,1,dx*kick,dy*kick,1.6) end
                      end)
                      if s.timberRecover then s.timberRecover(s,t,dx,dy,a.approachPeak,timber) end
                    end
                  end
                end
              end
            end
            if not a.impact and (moved>.045 or r22<.9985) then
              a.impact=s.clock
              a.hitSpeed=math.max(a.approachPeak or 0,s.previousSpeed or 0,t.speed)
              -- P13 bash bars below splitting class (timber .3-.75) still carry part of your speed through the trunk
              if timber>0 and timber<.75 and s.timberRecover and a.hitSpeed>=3 then
                local vx,vy=t.velocity.x,t.velocity.y
                local spd=math.sqrt(vx*vx+vy*vy)
                if spd>1 and (q.x-p.x)*vx+(q.y-p.y)*vy>0 then s.timberRecover(s,t,vx/spd,vy/spd,a.hitSpeed,timber) end
              end
              msg('I',string.format('Contact %s %d kg at %.1f m/s',q.group,a.u.mass,t.speed))
            elseif not a.impact and a.size=='heavy' and onShock then
              local hitRange=p.length+a.u.r+1.1
              if d2<=hitRange*hitRange then
                a.approachPeak=math.max(a.approachPeak or 0,t.speed)
                if s.clock>=(a.shockAt or 0) and a.approachPeak>=4.5 and (a.approachPeak-t.speed)>=2.2 then
                  a.shockAt=s.clock+1.4
                  onShock(s,q,p,a.approachPeak)
                  a.approachPeak=t.speed
                end
              else
                a.approachPeak=nil
              end
            end
            if a.impact then
              local age=s.clock-a.impact
              local cdx,cdy,cdz=lx-p.x,ly-p.y,lz-p.z
              local dist=math.sqrt(cdx*cdx+cdy*cdy+cdz*cdz)
              local keep=true
              if doVisuals or not a.view then
                keep=follow6DOF(s,tiles,a,lx,ly,lz,r00,r10,r20,r01,r11,r21,r02,r12,r22,moved,s.dt)
              end
              if not keep or
                 (q.pole and a.fallen and age>.22) or
                 (a.view and a.view.stillSince and s.clock-a.view.stillSince>.14 and dist>p.length+a.u.h+1.5) or
                 (age>2.4 and dist>a.u.h+10) or (age>6.5 and dist>p.length+a.u.h+1.5) then
                park(a)
              end
            end
            a.next=s.clock+(a.impact and 0 or d2>144 and .03 or 0)
          end
        end
      end
    end
  end
  s.armed=armed
  if #pool==0 then
    if t.speed>.35 then error('Trunk pool lost while moving') end
    M.prime(s,t.pos)
  end
  if s.clock>=(s.planAt or 0) then
    plan(s,tiles,t,p)
    s.planAt=s.clock+.02
  end
end

return M
