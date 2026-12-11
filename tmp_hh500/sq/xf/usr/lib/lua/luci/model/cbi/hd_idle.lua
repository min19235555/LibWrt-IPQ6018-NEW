require("nixio.fs")
m=Map("hd-idle",translate("HDD Idle"),
translate("HDD Idle is a utility program for spinning-down external "..
"disks after a period of idle time."))
s=m:section(TypedSection,"hd-idle",translate("Settings"))
s.anonymous=true
s:option(Flag,"enabled",translate("Enable"))
disk=s:option(Value,"disk",translate("Disk"))
disk.rmempty=true
for e in nixio.fs.glob("/dev/[sh]d[a-z]")do
disk:value(nixio.fs.basename(e))
end
s:option(Value,"idle_time_interval",translate("Idle time")).default=10
s.rmempty=true
unit=s:option(ListValue,"idle_time_unit",translate("Idle time unit"))
unit.default="minutes"
unit:value("minutes",translate("min"))
unit:value("hours",translate("h"))
unit.rmempty=true
return m
