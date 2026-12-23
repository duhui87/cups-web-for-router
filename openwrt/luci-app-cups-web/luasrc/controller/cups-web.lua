module("luci.controller.cups-web", package.seeall)

function index()
	if not nixio.fs.access("/etc/config/cups-web") then
		return
	end

	entry({"admin", "services", "cups-web"}, cbi("cups-web"), _("CUPS Web"), 61).dependent = true
	entry({"admin", "services", "cups-web", "status"}, call("act_status")).leaf = true
	entry({"admin", "services", "cups-web", "log"}, call("act_log")).leaf = true
	entry({"admin", "services", "cups-web", "action"}, post("act_action")).leaf = true
end

local function service_status()
	local util = require("luci.util")
	local uci = require("luci.model.uci").cursor()
	local result = util.ubus("service", "list", { name = "cups-web" })
	if type(result) ~= "table" then
		return { error = "service_unavailable" }
	end

	local service = result["cups-web"] or {}
	local instances = service.instances or {}
	local _, first_instance = next(instances)
	local instance = instances["cups-web"] or first_instance or {}
	local section = uci:get_first("cups-web", "cupsweb") or "main"
	local enabled = uci:get_bool("cups-web", section, "enabled")

	return {
		sections = {
			[section] = {
				enabled = enabled,
				running = instance.running == true,
				active = next(instance) ~= nil,
				pids = instance.running and instance.pid and { instance.pid } or {},
				listen_addr = uci:get("cups-web", section, "listen_addr") or "0.0.0.0:8080"
			}
		}
	}
end

function act_status()
	luci.http.header("Cache-Control", "no-store")
	luci.http.prepare_content("application/json")
	luci.http.write_json(service_status())
end

function act_log()
	local output = luci.sys.exec("logread -e cups-web 2>/dev/null | tail -c 131072")
	luci.http.header("Cache-Control", "no-store")
	luci.http.prepare_content("application/json")
	luci.http.write_json({
		content = output or "",
		truncated = #(output or "") >= 131072
	})
end

function act_action()
	local actions = { start = "start", stop = "stop", restart = "restart" }
	local command = actions[luci.http.formvalue("action")]
	if not command then
		luci.http.status(400, "Bad Request")
		luci.http.prepare_content("application/json")
		luci.http.write_json({ success = false, error = "invalid_action" })
		return
	end

	local code = luci.sys.call("/etc/init.d/cups-web " .. command .. " >/dev/null 2>&1")
	luci.http.prepare_content("application/json")
	luci.http.write_json({ success = code == 0, status = service_status() })
end
