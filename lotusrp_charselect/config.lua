Config = {}

Config.MaxCharacters = 2

Config.Currency = 'zł'

Config.DateFormat = '%Y-%m-%d'

Config.FadeInMs = 800
Config.FadeOutMs = 500

Config.Debug = true

Config.Studio = {
    pedCoords = vector3(501.45, 5605.36, 797.91),
    pedHeading = 355.01,

    camDistance = 3.5,
    camHeight = 0.3,
    camBackAngleOffset = 0.0,
    camSideOffset = 1.2,

    camLookHeightOffset = 0.1,

    camFov = 42.0,

    transitionMs = 2500,

    zoom = {
        min = 2.0,
        max = 5.5,
        step = 0.3,
    },
}

Config.Interaction = {
    rotationSensitivity = 6.0,
}

Config.Locale = {
    title = 'WYBÓR POSTACI',
    emptySlot = 'PUSTY SLOT',
    emptyHint = 'Kliknij "Stwórz nową" aby zacząć',
    labels = {
        gender = 'Płeć',
        birthdate = 'Data urodzenia',
        cash = 'Gotówka',
        bank = 'Bank',
    },
    genderMale = 'Mężczyzna',
    genderFemale = 'Kobieta',
    buttons = {
        select = 'PRZEJDŹ DALEJ',
        create = 'STWÓRZ NOWĄ',
    },
    errors = {
        identityNotReady = 'Kreator postaci (Etap 4) nie jest jeszcze dostępny',
        selectFailed = 'Nie udało się wczytać postaci',
    },
}
