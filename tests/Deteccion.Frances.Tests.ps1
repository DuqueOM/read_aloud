# La deteccion del frances frente al espanol y el ingles (ADR 0018, parte 8):
# frases que antes se leian con la voz equivocada.

BeforeAll {
    $raiz = Split-Path -Parent $PSScriptRoot
    . (Join-Path $raiz 'lib\ReadAloud.Core.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Languages.ps1')
    . (Join-Path $raiz 'lib\ReadAloud.Text.ps1')
    Set-DetectionLanguages -Languages @('es', 'en', 'fr')
}

AfterAll {
    Set-DetectionLanguages -Languages @('es', 'en')
}

Describe 'El frances con terminos en ingles o con palabras compartidas con el espanol' {
    It 'se detecta: <_>' -ForEach @(
        'La batterie de mon téléphone se vide en quelques heures.'
        'Vous trouverez ci-joint le document demandé.'
        'Désactive le feature flag si les erreurs continuent.'
        'La démo de vendredi montrera le nouveau design system.'
        'Le client demande un export en PDF avec son logo.'
        'On déploie d''abord sur l''environnement de staging.'
        'La nouvelle version consomme moins de mémoire.'
    ) {
        Get-DocumentLanguage -Text $_ | Should -Be 'fr'
    }
}

Describe 'El espanol sigue siendo espanol con el frances activo' {
    It 'no cambia: <_>' -ForEach @(
        'La batería del teléfono se me gasta en pocas horas.'
        'La actualización corrigió varios errores molestos.'
        'Se me perdieron las llaves entre el correo y la casa.'
        'El mes pasado se nos fue la luz tres veces.'
        'Me lo dijo en la puerta y se fue.'
        'En la mesa de la sala.'
    ) {
        Get-DocumentLanguage -Text $_ | Should -Be 'es'
    }
}
