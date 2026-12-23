m = Map("cups-web", translate("CUPS Web"),
	translate("A web based CUPS print management interface. It connects to the CUPS server on this router and lets users upload documents from a browser.")
	.. [[ <a href="https://github.com/hanxi/cups-web" target="_blank" rel="noopener noreferrer">]]
	.. translate("Project Homepage")
	.. [[</a>]]
)

s = m:section(TypedSection, "cupsweb")
s.anonymous = true
s.addremove = false
s:tab("status", translate("Status and actions"))
s:tab("basic", translate("Basic Settings"))
s:tab("advanced", translate("Advanced"))
s:tab("logs", translate("Logs"))

enabled = s:taboption("status", Flag, "enabled", translate("Enable"))
enabled.default = 0
enabled.rmempty = false

status = s:taboption("status", DummyValue, "_status", translate("Current status"))
status.template = "cups-web/status"

controls = s:taboption("status", DummyValue, "_actions", translate("Service control"))
controls.template = "cups-web/status"
controls.description = translate("Service actions use the saved settings. Save & Apply starts or stops the service according to Enable.")

listen_addr = s:taboption("basic", Value, "listen_addr", translate("Listen Address"),
	translate("Web UI listen address, for example 0.0.0.0:8080 or 192.168.1.1:8080."))
listen_addr.default = "0.0.0.0:8080"
listen_addr.rmempty = false

data_dir = s:taboption("basic", Value, "data_dir", translate("Data Directory"),
	translate("Persistent directory for the database, uploads, scans and fonts. Choose a writable mount with at least 256 MB free space, preferably USB or extroot."))
data_dir.default = "/etc/cups-web"
data_dir.rmempty = false
function data_dir.validate(self, value)
	if value and value:match("^/[^/]") and not value:find("%c") then
		return value
	end
	return nil, translate("Enter an absolute path for the data directory")
end

function data_dir.parse(self, section, novld)
	if self.readonly then return end
	local required = not not enabled:formvalue(section)
	local value = self:formvalue(section)
	if required and (value == nil or value == "") and not novld then
		self:add_error(section, "missing", translate("Enter an absolute path for the data directory"))
		return
	end
	local rmempty = self.rmempty
	self.rmempty = not required
	Value.parse(self, section, novld)
	self.rmempty = rmempty
end

cups_host = s:taboption("basic", Value, "cups_host", translate("CUPS Host"),
	translate("IPP endpoint of cupsd, for example 127.0.0.1:631. Ignored when a CUPS socket is configured."))
cups_host.default = "127.0.0.1:631"

cups_socket = s:taboption("basic", Value, "cups_socket", translate("CUPS Socket"),
	translate("Optional Unix socket path, for example /var/run/cups/cups.sock. Takes precedence over CUPS Host."))
cups_socket.placeholder = "/var/run/cups/cups.sock"

scan_cache_ttl = s:taboption("advanced", Value, "scan_cache_ttl", translate("Scanner Discovery Cache"),
	translate("scanimage -L can take about 17 seconds. 0 disables startup discovery. Use 60s, 24h or another Go duration after installing SANE."))
scan_cache_ttl.default = "0"

timezone = s:taboption("advanced", Value, "timezone", translate("Timezone"),
	translate("Leave empty to read /etc/TZ. Use an IANA name such as Asia/Shanghai only when the zoneinfo package is installed."))
timezone.placeholder = "Asia/Shanghai"

cookie_secure = s:taboption("advanced", Flag, "cookie_secure", translate("Secure Cookies"),
	translate("Enable when the Web UI is served over HTTPS through a reverse proxy."))
cookie_secure.default = 0

trusted_origins = s:taboption("advanced", Value, "trusted_origins", translate("Trusted Origins"),
	translate("Comma separated extra origins for reverse proxy deployments, for example https://print.example.com."))

ofd_jar = s:taboption("advanced", Value, "ofd_converter_jar", translate("OFD Converter Jar"),
	translate("Optional path to ofd-converter.jar. Leave empty to disable OFD uploads on the router."))

logs = s:taboption("logs", DummyValue, "_logs")
logs.template = "cups-web/log"
logs.description = translate("Shows the last 128 KiB of cups-web messages from the system log.")

function m.on_after_commit(map)
	local changes = map.uci:changes("cups-web")
	-- ucitrack reloads after a real change. If the user pressed Save & Apply
	-- without changing anything, no config.change event is emitted, so do one
	-- explicit reload to apply a manual start/stop.
	if type(changes) == "table" and not next(changes["cups-web"] or {}) then
		if luci.sys.call("/etc/init.d/cups-web reload >/dev/null 2>&1") ~= 0 then
			map.message = translate("Applying the service settings failed. Check the data directory and the system log.")
		end
	end
end

return m
