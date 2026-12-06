-- Page de TitanGrade dans Options → AddOns, faite avec les contrôles de
-- Blizzard (Settings.RegisterVerticalLayoutCategory), comme NanShield Forever.
-- Construite à ADDON_LOADED par TitanGrade.lua, quand la table sauvegardée existe.
local _, ns = ...
local L = ns.L

local VAR_PREFIX = "TitanGrade_"

function ns.BuildOptions()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then
        return
    end
    local db = ns.db
    local category, layout = Settings.RegisterVerticalLayoutCategory(L.title)
    local settings = {}

    local function Register(key, label, varType)
        local setting = Settings.RegisterAddOnSetting(category, VAR_PREFIX .. key, key, db,
            varType, label, ns.DEFAULTS[key])
        Settings.SetOnValueChangedCallback(VAR_PREFIX .. key, function() ns.Refresh() end)
        settings[key] = setting
        return setting
    end

    local function Slider(key, label, tip, lo, hi, step, suffix)
        local setting = Register(key, label, Settings.VarType.Number)
        local options = Settings.CreateSliderOptions(lo, hi, step)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v)
            return string.format("%d%s", v, suffix or "")
        end)
        Settings.CreateSlider(category, setting, options, tip)
    end

    local function Checkbox(key, label, tip)
        Settings.CreateCheckbox(category, Register(key, label, Settings.VarType.Boolean), tip)
    end

    -- Menu déroulant (Settings.CreateDropdown, ou CreateDropDown sur les
    -- clients plus anciens) ; sans lui, /tg profile reste disponible.
    local function Dropdown(key, label, tip, choices)
        local create = Settings.CreateDropdown or Settings.CreateDropDown
        if not (create and Settings.CreateControlTextContainer and Settings.VarType.String) then return end
        local setting = Register(key, label, Settings.VarType.String)
        local function GetOptions()
            local container = Settings.CreateControlTextContainer()
            for _, c in ipairs(choices) do container:Add(c[1], c[2], c[3]) end
            return container:GetData()
        end
        create(category, setting, GetOptions, tip)
    end

    local function Header(label)
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(label))
    end

    local function Button(label, buttonText, onClick, tip)
        layout:AddInitializer(CreateSettingsButtonInitializer(label, buttonText, onClick, tip, false))
    end

    Header(L.headerLook)
    local choices = {}
    for _, p in ipairs(ns.PROFILES) do
        local key = ns.PROFILE_LABELS[p]
        choices[#choices + 1] = { p, L[key], L[key .. "Tip"] }
    end
    Dropdown("profile", L.profile, L.profileTip, choices)
    local languages = { { "auto", L.languageAuto } }
    for _, lang in ipairs(ns.LANGUAGES) do languages[#languages + 1] = { lang[1], lang[2] } end
    Dropdown("language", L.language, L.languageTip, languages)
    Slider("scale", L.scale, L.scaleTip, 50, 250, 5, " %")
    Slider("width", L.width, L.widthTip, 160, 600, 10, " px")
    Slider("alpha", L.alpha, L.alphaTip, 10, 100, 5, " %")

    Header(L.headerLines)
    Checkbox("showDetails", L.showDetails, L.showDetailsTip)
    Checkbox("showMelee", L.showMelee, L.showMeleeTip)
    Checkbox("showSpell", L.showSpell, L.showSpellTip)
    Checkbox("showMeasured", L.showMeasured, L.showMeasuredTip)
    Button(L.statsOpen, L.statsOpenButton, function() ns.ToggleStats(true) end, L.statsOpenTip)

    Header(L.headerRules)
    Checkbox("classicCaps", L.classicCaps, L.classicCapsTip)

    Header(L.headerPosition)
    Button(L.move, L.moveButton, function()
        if ns.IsMoving() then
            ns.SetMoving(false)
            return
        end
        -- La fenêtre d'options couvre le panneau : on la ferme le temps du
        -- déplacement, elle se rouvre au verrouillage (clic droit ou Valider).
        if SettingsPanel and SettingsPanel:IsShown() then
            ns.reopenOptions = true
            HideUIPanel(SettingsPanel)
        end
        ns.SetMoving(true)
        print(L.chatMoving)
    end, L.moveTip)
    Button(L.resetPos, L.reset, ns.ResetPosition, L.resetPosTip)
    Checkbox("showMinimap", L.showMinimap, L.showMinimapTip)

    function ns.SetOption(key, value)
        if settings[key] then
            settings[key]:SetValue(value)
        else
            db[key] = value
        end
        ns.Refresh()
    end

    -- Le bouton « Par défaut » de Blizzard remet les réglages enregistrés ; on
    -- remet aussi la position, qui n'en est pas un.
    local function ResetExtras()
        db.pos = nil
        ns.Refresh()
    end
    if EventRegistry then
        EventRegistry:RegisterCallback("Settings.Defaulted", ResetExtras, category)
        EventRegistry:RegisterCallback("Settings.CategoryDefaulted", function(_, defaulted)
            if defaulted and defaulted.GetID and defaulted:GetID() == category:GetID() then
                ResetExtras()
            end
        end, category)
    end

    Settings.RegisterAddOnCategory(category)

    function ns.OpenOptions()
        Settings.OpenToCategory(category:GetID())
        return true
    end
end
