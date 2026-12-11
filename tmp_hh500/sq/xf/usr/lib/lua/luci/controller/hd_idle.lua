module("luci.controller.hd_idle",package.seeall)
function index()
if not nixio.fs.access("/etc/config/hd-idle")then
return
end
entry({"admin","nas"},firstchild(),"NAS",44).dependent=false
local e
e=entry({"admin","nas","hd_idle"},cbi("hd_idle"),_("HDD Idle"),60)
e.dependent=true
end
