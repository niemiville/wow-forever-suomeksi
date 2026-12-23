"""Exercise the WoW tooltip hooks with Lua 5.1."""
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None


@unittest.skipUnless(LuaRuntime, "requires lupa.lua51")
class MacroTooltipTest(unittest.TestCase):
    def test_action_refresh(self):
        lua = LuaRuntime()
        lua.execute("""
            local function noop() end
            WPS = {
                hooks = {}, OnLogin = function(fn) fn() end, Remember = noop,
                On = function(k) return k ~= "ui" end,
                OriginalKeyDown = function() return alt end,
                L = { spell = { [1] = {n="Tuli", d="Polttaa"}, [2] = {n="Jää"} },
                      item = { [3] = {n="Kivi"} } },
                Resolve = function(_, fi) return fi end, SpellDistances = function(s) return s end
            }
            C_Spell = {GetSpellDescription = function() return "Burns" end}
            Enum = {TooltipDataType = {Spell=1, Item=2}}
            TooltipDataProcessor = {AddTooltipPostCall = function(k, fn) posts[k] = fn end}
            posts = {}
            function CreateFrame() return {RegisterEvent=noop, SetScript=noop} end
            function hooksecurefunc(obj, method, fn) obj[method.."Hook"] = fn end
            function GetActionInfo(slot) if slot == 1 then return "macro", 99 end end
            GameTooltip = {
                SetAction=noop, Show=noop, IsShown=function() return true end,
                GetName=function() return "GameTooltip" end, NumLines=function() return 2 end,
                GetTooltipData=function() return data end,
                GetSpell=function() return "Ice", spell end
            }
            function line()
                return {GetText=function(self) return self.text end,
                        SetText=function(self,s) self.text=s end}
            end
            GameTooltipTextLeft1, GameTooltipTextLeft2 = line(), line()
        """)
        source = (Path(__file__).parents[1] / "Tooltips.lua").read_text(encoding="utf-8-sig")
        lua.execute(source, "test", lua.globals().WPS)
        lua.execute("""
            local tip, title, body = GameTooltip, GameTooltipTextLeft1, GameTooltipTextLeft2
            data = {type=1, id=1}
            for i=1,5 do
                title.text, body.text = "Fire", "Burns"
                posts[1](tip, data)
                if i%2 == 0 then title.text, body.text = "Fire", "Burns" end
                tip:SetActionHook(1)
                assert(title.text == "Tuli" and body.text == "Polttaa")
            end
            data, spell, title.text = {type=9, id=99}, 2, "Ice"
            tip:SetActionHook(1)
            assert(title.text == "Jää")
            data, title.text, alt = {type=2, id=3}, "Stone", true
            tip:SetActionHook(1)
            assert(title.text == "Stone")
            alt = false
            tip:SetActionHook(2)
            assert(title.text == "Stone")
            tip:SetActionHook(1)
            assert(title.text == "Kivi")
            data, title.text = {type=1, id=88}, "Unknown"
            tip:SetActionHook(1)
            assert(title.text == "Unknown")
        """)

    def test_native_wrath_refresh_between_timer_ticks(self):
        lua = LuaRuntime()
        lua.execute("""
            local function noop() end
            WPS = {
                hooks = {}, L = {}, tooltipHandled = {}, Remember = noop,
                OnLogin = function(fn) fn() end, On = function() return true end,
                OriginalKeyDown = function() return alt end
            }
            function CreateFrame() return {RegisterEvent=noop, SetScript=noop} end
            function InCombatLockdown() return false end
            C_Timer = {NewTicker = noop}
            local function visible() return true end
            GameTooltip = {
                HookScript=function(self,k,fn) self[k]=fn end,
                GetObjectType=function() return "GameTooltip" end,
                IsVisible=visible, IsShown=visible, Show=noop, GetChildren=noop,
                GetRegions=function() return GameTooltipTextLeft1, mana end
            }
            local function line(text)
                return {text=text, IsVisible=visible,
                        GetObjectType=function() return "FontString" end,
                        GetParent=function() return GameTooltip end,
                        GetText=function(self) return self.text end,
                        SetText=function(self,s) self.text=s end}
            end
            GameTooltipTextLeft1, mana = line("Wrath"), line("18 Mana")
            raw = "Causes 59 to 64 Nature damage to the target."
            GameTooltipTextLeft2, GameTooltipTextLeft3 = mana, line(raw)
            GameTooltip.GetName = function() return "GameTooltip" end
            GameTooltip.NumLines = function() return 3 end
            WPS.SpellDistances = function(s) return s end
            C_Spell = {GetSpellDescription=function(id)
                if id == 5177 then return raw end
                return "Causes 12 to 15 Nature damage to the target."
            end}
        """)
        for path in ("Data/fiFI/Spell.lua", "Template.lua", "Tooltips.lua", "UI.lua"):
            source = (Path(__file__).parents[1] / path).read_text(encoding="utf-8-sig")
            lua.execute(source, "test", lua.globals().WPS)
        lua.execute("""
            local tip, title = GameTooltip, GameTooltipTextLeft1
            local translations = {Wrath="Vihanpurkaus", ["18 Mana"]="18 manaa"}
            local calls = 0
            WPS.UITranslateTooltip = function(s)
                calls = calls + 1
                return translations[s]
            end
            tip:OnShow()
            assert(title.text == "Vihanpurkaus")
            local body = GameTooltipTextLeft3
            local expected = "Aiheuttaa kohteelle 59–64 pistettä luontovahinkoa."
            assert(body.text == expected, body.text)
            for i=1,68 do
                body.text = raw
                title.text, mana.text = "Wrath", "18 Mana"
                tip:OnUpdate()
                assert(title.text == "Vihanpurkaus" and mana.text == "18 manaa")
                assert(body.text == expected, body.text)
                local before = calls
                tip:OnUpdate()
                assert(calls == before)
            end
            alt, title.text, body.text = true, "Wrath", raw
            tip:OnUpdate()
            assert(title.text == "Wrath" and body.text == raw)
            alt = false
            tip:OnUpdate()
            assert(title.text == "Vihanpurkaus")
            assert(body.text == expected)
            title.text, body.text = "Wrath", "Unknown description"
            tip:OnUpdate()
            assert(body.text == "Unknown description")
            title.text = "Unknown"
            tip:OnUpdate()
            assert(title.text == "Unknown")
            WPS.tooltipHandled[tip], title.text = true, "Wrath"
            tip:OnUpdate()
            assert(title.text == "Wrath")
        """)
