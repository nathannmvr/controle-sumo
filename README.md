# Controle Sumô — app de controle e telemetria BLE

App Flutter (Android/iOS) para o robô `SUMO-NANO-ESP32` (firmware
`SumoNanoESP32.ino`), feito a partir da especificação em
[docs/APP_CONTROLE_TELEMETRIA.md](docs/APP_CONTROLE_TELEMETRIA.md).

## Preparar e rodar

1. Instale o [Flutter SDK](https://docs.flutter.dev/get-started/install) (canal stable)
   e o Android Studio (Android SDK). Para iOS é preciso um Mac com Xcode.
2. Gere as pastas `android/` e `ios/` e aplique as permissões BLE:

   ```powershell
   powershell -ExecutionPolicy Bypass -File tool\setup_platforms.ps1
   ```

3. Testes e execução em um aparelho real (BLE não funciona no emulador):

   ```powershell
   flutter test
   ```

   ```powershell
   flutter run
   ```

O `pubspec.lock` gerado no primeiro `pub get` trava as versões. O
`flutter_blue_plus` está na série 1.35.x.

## Telas

| Aba | O que faz |
| :-- | :-- |
| **Radar** (inicial) | Busca robôs pelo Service UUID `e7d80001-…` ou nome `SUMO*`, mostra RSSI e as instruções do PIN. |
| **Cockpit** | Estado com a cor do LED do robô, modo AUTO/MANUAL, estratégia S1–S3, **PARAR**, **INICIAR** e **STATUS**, log de comandos/respostas. |
| **Manual** | Tela cheia na horizontal. Setas frente/trás à esquerda e esquerda/direita à direita, que viram `DRIVE,E,D`. PARAR no centro. |
| **Sensores** | Barras dos 3 Sharp, histórico de ~30 s, chassi com os 4 TCRT5000, gravação manual. |
| **Config** | Lê as 19 chaves via `GETCFG`, edita com `SET` dentro dos limites, `RESETCFG`. Inclui inversão independente dos motores esquerdo e direito. |
| **Lutas** | Sessões gravadas, métricas estimadas e exportação CSV/JSON. |

## Releases automáticas (GitHub Actions)

O workflow [.github/workflows/android-release.yml](.github/workflows/android-release.yml) roda a análise e os testes, depois gera o APK de release:

- **Push na `main`:** publica uma Release `v<versão>-build.<n>` com o APK assinado e também deixa o APK como artefato da execução.
- **Pull request para a `main`:** gera o APK como artefato da execução, sem criar Release.

A versão vem de `version:` no `pubspec.yaml`. O número do build é o número da execução no GitHub.

O APK é assinado com a chave da equipe, guardada nos Secrets do repositório: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` e `ANDROID_KEY_PASSWORD`. Por isso as versões novas instalam por cima das antigas. Para gerar um release assinado localmente, crie `android/key.properties` (não vai para o Git) com `storeFile`, `storePassword`, `keyAlias` e `keyPassword`. Sem esse arquivo, o build usa a chave de debug.

## Atualização do app Android

Na tela Radar, o grupo **Atualização do app** permite consultar a última Release do GitHub, baixar o APK e abrir o instalador do Android. Na primeira atualização, o sistema pode pedir que o usuário permita instalações desta fonte e sempre pede confirmação para instalar. Para substituir a versão instalada, a Release precisa usar a mesma chave de assinatura. No iOS, atualizações seguem o canal de distribuição do app, como App Store ou TestFlight.

## Identidade visual

O visual segue o site da Vulkaris Robotics Team (vulkaris.vercel.app).

- **Cores:** azul `#4FC3F7`, laranja `#FF6B1A` e fundo `#0F1117`, além das cores do tema claro do site. A paleta está em `VulkarisColors`, em [lib/ui/theme.dart](lib/ui/theme.dart).
- **Fontes:** Orbitron para títulos e Inter para o texto, guardadas em `assets/fonts/` com a licença SIL OFL. Textos com til (ã, õ) usam Inter, porque o til da Orbitron parece uma crase.
- **Logo:** [assets/images/vulkaris_logo.png](assets/images/vulkaris_logo.png), usado no cabeçalho do Radar, na barra superior, no ícone Android e na tela de abertura.
- **Cores fixas:** o botão PARAR continua vermelho e o indicador de estado continua com as cores do LED físico do robô, em qualquer tema.

## Modo demonstração (sem robô)

Na tela Radar, toque em **Modo demonstração (sem robô)**. O app conecta a um
robô simulado ([lib/data/simulated_robot.dart](lib/data/simulated_robot.dart))
que responde como o firmware:

- Mesmos comandos, respostas `OK`/`ERR`/`CFG` e Status/Sensores a cada 500 ms.
- Recusas iguais às do robô: `ERR,START,TEST` com TEST=1, `ERR,CFG,STATE`
  fora de STOP, `ERR,CFG,RANGE` com RMIN > RMAX.
- AUTO entra em busca imediatamente; MANUAL também inicia sem contagem. O limite
  `MANUAL` é aplicado ao `DRIVE` e o dead-man é de 350 ms.
- Um dojo de 154 cm com um adversário andando, Sharp com cone de visão e os
  TCRT5000 nos cantos.
- No autônomo, busca conforme S1/S2/S3, ataque ao ver o alvo e fuga da
  borda (RMIN–RMAX + TURN). No manual, encostar na linha gera `FAULT`.

O simulador começa com TEST=1, como o firmware: desative TEST na aba Config
para poder dar START. O menu ⋮ tem **Simular queda do link (demo)** para testar
o aviso de desconexão e a reconexão. A faixa roxa no topo indica que nenhum
robô real está conectado. As lutas do simulador também são gravadas, com o
dispositivo `SIMULADOR`.

## Como o app segue o protocolo

- **Pareamento**: logo após conectar, o app escreve `STATUS` na característica
  Comando (exige autenticação). Isso abre o diálogo de PIN do sistema; no
  Android o app chama `createBond()` antes. O PIN aparece no Monitor Serial.
  O app não tem campo de PIN.
- **MTU**: o app não pede MTU maior (`connect(mtu: null)`).
- **Um comando por vez**: a característica Resposta guarda só a última
  mensagem, então comandos com resposta passam por uma fila e cada um espera
  seu `OK`/`ERR`/`CFG` (com uma releitura da característica se a notificação
  não chegar). `STOP` fura a fila.
- **Confirmação em duas etapas**: `OK,...` confirma que o firmware aceitou;
  START/STOP/MODE/S1–S3 também esperam a mudança aparecer no Status.
- **Status desatualizado**: sem Status por mais de 1,5 s, o app mostra um
  aviso e bloqueia START, ajustes e direção manual (PARAR continua liberado).
- **Manual**: com a tela de setas aberta e o Status em `MANUAL`, o app envia
  `DRIVE` a cada 100 ms: as setas pressionadas, ou `DRIVE,0,0` (parado) quando
  nenhuma está pressionada. Esse envio contínuo mantém o firmware em MANUAL,
  porque sem comandos por 350 ms ele volta a STOP. Ao sair da tela, pôr o app
  em segundo plano, perder o link ou tocar PARAR, o app para de enviar e o
  dead-man do firmware leva o robô a STOP. Para voltar a dirigir é preciso
  INICIAR de novo.
- **Config**: mostra só valores confirmados pelo firmware. Edição só em STOP.
  Valida os limites e `RMIN ≤ RMAX` localmente. Pede confirmação destacada para
  `TEST=0` e `BLEFS=0`.
- **Registro**: cada partida (do START até STOP/FAULT ou desconexão) é gravada
  no SQLite com `received_at`, o horário em que o celular recebeu o dado, e não
  o horário do ESP32. As métricas são estimativas.

## Estrutura

```
lib/
  core/   constantes BLE, parsers, chaves de config, métricas e CSV/JSON (Dart puro, testado)
  data/   SumoBleService (flutter_blue_plus), SQLite, exportação, preferências
  state/  RobotController, ConfigController, ManualDriveController, SessionRecorder
  ui/     telas e widgets
test/     testes dos parsers, filtro de respostas, mixagem, limites e métricas
tool/     setup_platforms.ps1
```

## Testes de ringue (fase 4 da especificação)

Os testes de ringue precisam do robô real: corte pelo app a 1/5/10 m, queda
de link com `BLEFS=1` e `BLEFS=0`, dead-man manual com `BLEFS=0`, borda no
manual gerando `FAULT`, persistência após reiniciar e `RESETCFG`.
