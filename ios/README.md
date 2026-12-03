# Brasa Caja — iOS

Aplicación nativa SwiftUI (iOS/iPadOS 16 o posterior). Conserva la API PHP y la autenticación de Brasa Caja.

- `App/`: punto de entrada.
- `Models/`: datos recibidos de la API y comanda.
- `Services/`: cliente HTTP/JSON y errores.
- `ViewModels/`: estado observable compartido (`AppViewModel`) y lógica por área (Auth, Caja, Cocina, Admin, Ventas).
- `Views/`: pantallas y formularios; `Views/Editors/` contiene los editores del catálogo e inventario.
- `Components/`: tarjetas, campos, botones y elementos reutilizables.
- `Theme/`: paleta, paneles, estilos y formato de moneda.
- `Resources/Assets.xcassets/`: fotografías originales, copiadas sin modificar Flutter.

La fuente de verdad de la sesión y del estado remoto es `AppViewModel`. Los ViewModels por área trabajan con la misma instantánea de datos y no duplican la sesión, el carrito ni el sondeo periódico. Las mutaciones usan el mismo servicio y sus claves idempotentes.

## Compilar

Desde la raíz del repositorio:

```sh
open ios/BrasaCaja.xcodeproj
```

En Xcode, selecciona el esquema BrasaCaja, un simulador iPhone/iPad y ejecuta Cmd+B y Cmd+R. No requiere CocoaPods ni paquetes externos. La compilación y las pruebas visuales se deben realizar en macOS.
