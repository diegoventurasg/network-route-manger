# Network Route Manager

Aplicativo desktop para Windows (Flutter + Material Design 3) para gerenciar associações entre endereços IPv4 e interfaces de rede do computador utilizando rotas estáticas `/32` do Windows.

## Recursos

- **Consulta de interfaces e rotas sem privilégios administrativos**: exibe adaptadores (`InterfaceIndex`, IPv4, gateway padrão e estado) e rotas IPv4 ativas/persistentes diretamente do Windows.
- **Associações IP → Interface**: cadastro, edição e remoção com validação estrita de IPv4 e suporte a rotas temporárias (`route add`) e persistentes (`route -p add`).
- **Detecção automática de topologia**: utiliza rota via gateway para destinos externos ou associação direta à interface (`0.0.0.0 IF <índice>`) quando não há gateway ou o IP pertence à sub-rede local da interface.
- **Elevação via UAC sob demanda**: quando executado como usuário padrão, solicita elevação pelo UAC apenas nas operações de adicionar ou remover rotas.
- **Persistência local**: salva os cadastros em `%APPDATA%\NetworkRouteManager\routes.json` e compara continuamente com a tabela real do Windows para indicar status **Ativa** ou **Inativa**.

## Estrutura do projeto

```text
lib/
├── main.dart
├── models/
│   ├── network_interface.dart
│   └── route_entry.dart
├── pages/
│   └── home_page.dart
├── services/
│   ├── network_service.dart
│   ├── route_service.dart
│   └── storage_service.dart
└── widgets/
    └── route_form.dart
```

## Requisitos para build Windows

- Flutter SDK (canal `stable`)
- Windows 10/11 (x64)
- Visual Studio com o workload **Desenvolvimento para desktop com C++** (*Desktop development with C++*)

## Desenvolvimento e testes

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

## Compilação para Release

```powershell
flutter build windows --release
```

O executável e as bibliotecas necessárias serão gerados em:

```text
build\windows\x64\runner\Release\
```