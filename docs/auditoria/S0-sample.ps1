$lines = @('# Informe de la semana')
$lines += foreach ($i in 1..5) {
    "El equipo revisa los cambios del proyecto antes de entregar el informe."
}
$lines += foreach ($i in 1..22) {
    "El equipo revisa los cambios del proyecto antes de entregar el informe. Los archivos deben quedar listos para la siguiente semana."
}
$lines += foreach ($i in 1..43) { "- Revisar el pull request de GitHub y confirmar los cambios del equipo." }
$lines += foreach ($i in 1..51) { "| Proyecto $i | Archivo de 24 MB con 12 informes |" }
$lines -join "`n`n"
