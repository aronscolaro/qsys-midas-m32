-- Run from the plugin directory with Lua 5.3.
local plugin = "Midas M32.qplug"
local host, port = "192.0.2.32", 10023
local channelFader, channelOn = "/ch/01/mix/fader", "/ch/01/mix/on"
local channelName = "/ch/01/config/name"
local recallAddress = "/-action/goscene"

local function equal(actual, expected)
    assert(actual == expected, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

local function packet(address, types, ...)
    local args = { ... }
    local function padded(value)
        return string.pack("z", value) .. string.rep(string.char(0), (3 - #value) % 4)
    end
    local output = { padded(address), padded("," .. types) }
    for index = 1, #types do
        local tag = types:sub(index, index)
        if tag == "s" then
            output[#output + 1] = padded(args[index])
        else
            output[#output + 1] = string.pack(tag == "f" and ">f" or ">i4", args[index])
        end
    end
    return table.concat(output)
end

local function command(data)
    local address = string.unpack("z", data)
    local typeOffset = 1 + 4 * (1 + math.floor(#address / 4))
    local types = string.unpack("z", data, typeOffset)
    local valueOffset = typeOffset + 4
    if types == "," then equal(#data, valueOffset - 1) end
    if types == ",f" then return address, types, string.unpack(">f", data, valueOffset) end
    if types == ",i" then return address, types, string.unpack(">i4", data, valueOffset) end
    equal(types, ",")
    return address, types
end

local design = setmetatable({}, { __index = _G })
assert(loadfile(plugin, "t", design))()
local properties = design.GetProperties()
equal(#properties, 2)
equal(properties[1].Name, "M32 IP Address")
equal(properties[2].Name, "Local IP Address (optional)")
local definitions = {}
for _, definition in ipairs(design.GetControls()) do
    assert(not definitions[definition.Name], "duplicate control " .. definition.Name)
    definitions[definition.Name] = definition
end

local pages = design.GetPages()
equal(#pages, 11)
equal(pages[9].name, "Matrices")
equal(pages[11].name, "Scenes & Mute Groups")
local visible = {}
for index = 1, #pages do
    local layout, graphics = design.GetControlLayout({ page_index = { Value = index } })
    local hasCredit = false
    for _, graphic in ipairs(graphics) do
        if graphic.Text == "Developed by Aron Scolaro (aronscolaro.com)" then
            hasCredit = true
        end
    end
    assert(hasCredit, "credit missing on " .. pages[index].name)
    for name, control in pairs(layout) do
        assert(definitions[name], "undefined layout control " .. name)
        if control.Style ~= "None" then
            visible[name] = true
            assert(control.Position[1] + control.Size[1] <= 1040)
            assert(control.Position[2] + control.Size[2] <= 418)
        end
        if definitions[name].UserPin then assert(control.PrettyName) end
    end
    equal(layout.MainLRFader.Style, "Fader")
    equal(layout.MainMCMute.Style, "Button")
    equal(layout.Refresh.Legend, "Resync")
    equal(layout.Ready.PrettyName, "Network~Synchronized")
end
for name in pairs(definitions) do
    assert(visible[name] or name == "Ready", "control missing from all pages " .. name)
end

local function fakeConsole()
    local parameters = {}
    local function strip(base, mix)
        parameters[mix .. "/fader"] = { "f", 0.75 }
        parameters[mix .. "/on"] = { "i", 1 }
        parameters[base .. "/config/name"] = { "s", "Console" }
    end
    for prefix, count in pairs({ ch = 32, auxin = 8, fxrtn = 8, bus = 16, mtx = 6 }) do
        for index = 1, count do
            local base = string.format("/%s/%02d", prefix, index)
            strip(base, base .. "/mix")
        end
    end
    for index = 1, 8 do
        local base = "/dca/" .. index
        strip(base, base)
    end
    strip("/main/st", "/main/st/mix")
    strip("/main/m", "/main/m/mix")
    for index = 1, 6 do
        parameters["/config/mute/" .. index] = { "i", 0 }
    end
    parameters[channelName][2] = "Microphone 1"
    return { model = "M32R", online = true, parameters = parameters, scenes = { [7] = "Presentation", [99] = "Closing" } }
end

local function start(target, options)
    options = options or {}
    local lab = { time = 0, outgoing = {}, inbox = {}, sockets = {}, errors = {}, console = fakeConsole() }
    local controls = {}
    for name in pairs(definitions) do
        -- Values saved in a design can differ from the console when the Core starts.
        controls[name] = { Position = 1, Value = 0, Boolean = true, String = "" }
    end
    lab.controls = controls

    function lab:receive(data, address, sourcePort)
        local socket = self.sockets[#self.sockets]
        socket.EventHandler(socket, { Data = data, Address = address or host, Port = sourcePort or port })
    end

    function lab:send(data, destination, destinationPort)
        equal(destination, host)
        equal(destinationPort, port)
        if self.failSend then error("simulated send failure") end
        local address, tags, value = command(data)
        self.outgoing[#self.outgoing + 1] = { address, tags, value, bytes = data, time = self.time }
        local console = self.console
        if not console.online then return end
        local parameter = console.parameters[address]
        local scene, field = address:match("^/%-show/showfile/scene/(%d%d%d)/(%w+)$")
        local reply
        if address == "/info" then
            reply = packet(address, "ssss", "V2.05", "osc-server", console.model, "4.15")
        elseif parameter and tags == "," then
            if not self.dropRead or self.dropRead ~= address then
                reply = packet(address, parameter[1], parameter[2])
            end
        elseif parameter then
            equal(tags, "," .. parameter[1])
            if self.dropWrite ~= address then parameter[2] = value end
            -- XRemote can omit the echo for a write from this same client.
        elseif scene then
            local name = console.scenes[tonumber(scene)]
            if field == "name" then
                reply = packet(address, "s", name or "")
            elseif field == "hasdata" then
                reply = packet(address, "i", name and 1 or 0)
            end
        elseif address == recallAddress then
            assert(console.scenes[value], "recall of an empty or wrong slot")
            console.parameters[channelFader][2] = 0.5
            console.parameters[channelOn][2] = 0
        else
            equal(address, "/xremote")
            equal(tags, ",")
        end
        if reply then self.inbox[#self.inbox + 1] = reply end
    end

    function lab:advance(seconds)
        for _ = 1, math.floor(seconds / 0.05 + 0.5) do
            self.time = self.time + 0.05
            self.timer.EventHandler()
            local replies = self.inbox
            self.inbox = {}
            for _, data in ipairs(replies) do self:receive(data) end
        end
    end

    function lab:operate(name, aspect, value)
        local control = controls[name]
        control[aspect] = value
        control.EventHandler(control)
    end

    function lab:trigger(name)
        controls[name].EventHandler(controls[name])
    end

    function lab:matches(address, types)
        local found = {}
        for _, message in ipairs(self.outgoing) do
            if (not address or address == message[1]) and (not types or types == message[2]) then
                found[#found + 1] = message
            end
        end
        return found
    end

    lab.failOpen = options.failOpen
    local env = setmetatable({
        Controls = controls,
        Properties = {
            ["M32 IP Address"] = { Value = target },
            ["Local IP Address (optional)"] = { Value = options.localIp or "" }
        },
        print = function(_, detail) lab.errors[#lab.errors + 1] = tostring(detail) end,
        Timer = {
            Now = function() return lab.time end,
            New = function()
                lab.timer = { Start = function(_, interval) equal(interval, 0.05) end }
                return lab.timer
            end
        },
        UdpSocket = {
            New = function()
                local socket = {}
                function socket:Open(ip, listenPort)
                    equal(listenPort, nil)
                    self.bindIp = ip
                    if lab.failOpen then error("simulated bind failure") end
                    self.open = true
                end
                function socket:Close()
                    self.open = false
                end
                function socket:Send(destination, destinationPort, data)
                    assert(self.open)
                    lab:send(data, destination, destinationPort)
                end
                lab.sockets[#lab.sockets + 1] = socket
                return socket
            end
        }
    }, { __index = _G })
    assert(loadfile(plugin, "t", env))()
    return lab
end

for _, target in ipairs({ "", "256.0.2.32", "192.0.2", "0.0.0.0", "224.0.2.32" }) do
    local unconfigured = start(target)
    equal(#unconfigured.sockets, 0)
    equal(unconfigured.controls.Online.Boolean, false)
end
equal(#start(host, { localIp = "not-an-ip" }).sockets, 0)

local lab = start(" 192.0.2.32 ", { localIp = "192.0.2.5" })
local controls = lab.controls
equal(#lab.sockets, 1)
equal(lab.sockets[1].bindIp, "192.0.2.5")
equal(lab.outgoing[1].bytes, "/info\0\0\0,\0\0\0")
local info = packet("/info", "ssss", "V2.05", "osc-server", "M32R", "4.15")
lab:receive(info, "192.0.2.33")
lab:receive(info, host, 10024)
lab:receive(info:sub(1, -3))
equal(controls.Online.Boolean, false)
lab:receive(packet("/info", "ssss", "V2.05", "osc-server", "X32", "4.15"))
assert(controls.Status.String:find("X32", 1, true))
lab:operate("MainLRFader", "Position", 0.98)
lab:trigger("RecallScene")
lab:advance(4)
assert(controls.Ready.Boolean, controls.Status.String .. " " .. table.concat(lab.errors, ", "))
equal(controls.CH01Fader.Position, 0.75)
equal(controls.CH01Level.String, "0.0 dB")
equal(controls.CH01Mute.Boolean, false)
equal(controls.CH01Name.String, "Microphone 1")
equal(controls.Status.String, "Connected and synchronized")
equal(controls.MainLRFader.IsDisabled, false)
equal(controls.MuteGroup6.Boolean, false)
equal(#lab:matches(nil, ",i"), 0)
equal(#lab:matches(nil, ",f"), 0)
for address in pairs(lab.console.parameters) do
    equal(#lab:matches(address, ","), 1)
end

lab:operate("CH01Fader", "Position", 0.37)
lab:operate("CH01Fader", "Position", 0.50)
lab:advance(0.5)
local writes = lab:matches(channelFader, ",f")
equal(#writes, 1)
equal(writes[1].bytes, "/ch/01/mix/fader\0\0\0\0,f\0\0\63\0\0\0")
equal(controls.CH01Level.String, "-10.0 dB")
lab:operate("CH01Mute", "Boolean", true)
lab:operate("DCA08Mute", "Boolean", true)
lab:operate("MuteGroup6", "Boolean", true)
lab:advance(0.5)
equal(lab:matches(channelOn, ",i")[1][3], 0)
equal(lab:matches("/dca/8/on", ",i")[1][3], 0)
equal(lab:matches("/config/mute/6", ",i")[1][3], 1)
lab:operate("CH01Mute", "Boolean", false)
lab:advance(0.3)
equal(lab:matches(channelOn, ",i")[2][3], 1)

lab.dropWrite = channelFader
lab:operate("CH01Fader", "Position", 1)
lab:advance(0.5)
equal(controls.CH01Fader.Position, 0.5)
equal(#lab:matches(channelFader, ",f"), 2)
lab.dropWrite = nil

lab.console.parameters[channelFader][2] = 0.25
lab:receive(packet(channelFader, "f", 0.25))
lab:receive(packet(channelName, "s", "Vocals"))
lab:receive(packet(channelOn, "i", 0))
lab:receive(packet(channelFader, "f", 0 / 0))
lab:receive(packet(channelFader, "f", 1.01))
lab:receive(packet(channelFader, "i", 0))
lab:receive(packet(channelFader, "f", 0.6), "192.0.2.88")
lab:advance(0.2)
equal(controls.CH01Fader.Position, 0.25)
equal(controls.CH01Level.String, "-30.0 dB")
equal(controls.CH01Name.String, "Vocals")
equal(controls.CH01Mute.Boolean, true)
equal(#lab:matches(channelFader, ",f"), 2)
equal(#lab:matches(channelOn, ",i"), 2)

-- Silent packet loss and reconnection must not replay edits.
lab.console.online = false
lab:advance(7.3)
equal(controls.Online.Boolean, false)
equal(controls.Ready.Boolean, false)
equal(controls.Status.String, "No reply from M32. Reconnecting")
equal(controls.CH01Level.String, "—")
equal(controls.CH01Fader.IsDisabled, true)
lab:operate("CH01Fader", "Position", 0.9)
lab:operate("CH01Mute", "Boolean", false)
lab:trigger("RecallScene")
lab.console.parameters[channelFader][2] = 0.0625
lab.console.online = true
lab:advance(5.5)
equal(controls.Ready.Boolean, true)
equal(controls.CH01Fader.Position, 0.0625)
equal(controls.CH01Level.String, "-60.0 dB")
equal(#lab:matches(channelFader, ",f"), 2)
equal(#lab:matches(channelOn, ",i"), 2)
local remotes = #lab:matches("/xremote", ",")
lab:advance(5.3)
assert(#lab:matches("/xremote", ",") > remotes, "subscription not renewed")

-- Refresh repairs a change when an unsolicited report is lost.
lab.console.parameters[channelFader][2] = 0
lab:trigger("Refresh")
lab:advance(0.3)
equal(controls.CH01Level.String, "−∞ dB")
lab.console.parameters[channelOn][2] = 1
lab:advance(30)
equal(controls.CH01Mute.Boolean, false)
equal(#lab:matches(channelOn, ",i"), 2)

-- Scene selection queries the zero-based slot, and only the trigger writes it.
lab:trigger("RecallScene")
equal(#lab:matches(recallAddress), 0)
lab:operate("SceneNumber", "Value", 99)
lab:advance(0.3)
equal(controls.SceneName.String, "Closing")
equal(controls.SceneAvailable.Boolean, true)
lab:operate("SceneNumber", "Value", 7)
lab:trigger("RecallScene")
equal(#lab:matches(recallAddress), 0)
lab:receive(packet("/-show/showfile/scene/099/hasdata", "i", 1))
equal(controls.SceneAvailable.Boolean, false)
lab:advance(0.3)
equal(controls.SceneName.String, "Presentation")
equal(controls.SceneAvailable.Boolean, true)
lab:operate("CH01Fader", "Position", 0.95)
lab:trigger("RecallScene")
equal(lab:matches(recallAddress)[1][3], 7)
equal(controls.Ready.Boolean, false)
equal(controls.CH01Fader.IsDisabled, true)
equal(controls.SceneStatus.String, "Recall command sent for scene 007")
lab:receive(packet(channelFader, "f", 0.25))
equal(controls.CH01Fader.IsDisabled, true)
lab:advance(4.3)
equal(controls.CH01Fader.Position, 0.5)
equal(controls.CH01Mute.Boolean, true)
equal(controls.Ready.Boolean, true)
equal(#lab:matches(channelFader, ",f"), 2)
equal(#lab:matches(recallAddress), 1)

local transport = start(host, { failOpen = true })
equal(transport.controls.Online.Boolean, false)
transport.failOpen = false
transport:advance(5.4)
equal(transport.controls.Ready.Boolean, true)
transport.failSend = true
transport:operate("CH01Fader", "Position", 0.6)
transport:advance(0.1)
equal(transport.controls.Online.Boolean, false)
equal(transport.sockets[#transport.sockets].open, false)
transport.failSend = false
transport:advance(5.4)
equal(transport.controls.Ready.Boolean, true)
equal(#transport:matches(channelFader, ",f"), 0)

print("OK: layout, 246 OSC points, bidirectional mixing, readback, scene recall and recovery")
