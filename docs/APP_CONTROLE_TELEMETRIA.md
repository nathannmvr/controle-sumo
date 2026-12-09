# Especificação de Arquitetura e Desenvolvimento: Aplicativo de Controle e Telemetria para Robô de Sumô

Este documento especifica o aplicativo móvel Android/iOS e o protocolo BLE do firmware [`SumoNanoESP32.ino`](firmware/SumoNanoESP32/SumoNanoESP32.ino). A especificação prevê operar em modo autônomo ou manual, ajustar parâmetros de operação, acompanhar telemetria e confirmar a aceitação dos comandos. O projeto Flutter ainda precisa ser criado; os trechos Dart abaixo são referências de implementação. O firmware já oferece os comandos BLE correspondentes.

---

## 1. Análise Técnica do Firmware (`SumoNanoESP32.ino`)

A análise estática do código-fonte revela uma arquitetura orientada a estados com foco estrito em segurança de ringue, controle via rádio BLE e telemetria periódica.

### 1.1. Identificação e Serviços BLE

O microcontrolador ESP32-S3 da **Arduino Nano ESP32** expõe uma pilha Bluetooth Low Energy através da biblioteca **NimBLE-Arduino**:

* **Nome de Anúncio (Device Name):** `SUMO-NANO-ESP32`
* **Service UUID Primário:** `e7d80001-5401-478d-87a5-fc70d8c5e000`

```
   +--------------------------------------------------------------------------+
   |                  Serviço BLE: e7d80001-...-e000                          |
   +--------------------------------------------------------------------------+
       |
       +---> Característica Comando  (UUID: e7d80002-...-e000) [WRITE/AUTHEN]
       |
       +---> Característica Status   (UUID: e7d80003-...-e000) [READ/NOTIFY]
       |
       +---> Característica Sensores (UUID: e7d80004-...-e000) [READ/NOTIFY]
       |
       +---> Característica Resposta (UUID: e7d80005-...-e000) [READ/NOTIFY]
```

### 1.2. Características e Propriedades

| Característica | UUID | Propriedades BLE | Descrição e Requisitos |
| :--- | :--- | :--- | :--- |
| **Comando** | `e7d80002-5401-478d-87a5-fc70d8c5e000` | `WRITE`, `WRITE_ENC`, `WRITE_AUTHEN` | Recebe strings UTF-8 de comando. **Exige pareamento criptografado com autenticação (PIN/Passkey)**. |
| **Status** | `e7d80003-5401-478d-87a5-fc70d8c5e000` | `READ`, `NOTIFY` | Notificado a cada **500 ms** e quando estado, modo, estratégia ou flags de borda mudam. Tamanho ≤ 20 bytes. |
| **Sensores** | `e7d80004-5401-478d-87a5-fc70d8c5e000` | `READ`, `NOTIFY` | Notificado junto do status. Informa distâncias dos 3 Sharp e estado dos 4 TCRT5000. |
| **Resposta** | `e7d80005-5401-478d-87a5-fc70d8c5e000` | `READ`, `NOTIFY` | Respostas de aplicação a comandos, erros de validação e leitura de configuração; mensagens de até 20 bytes. |

### 1.3. Mecanismo de Pareamento e Segurança (Pairing & Bonding)

O firmware exige autenticação de pareamento antes de aceitar comandos, o que reduz o risco de comandos não autorizados. Isso não impede interferência ou bloqueio de rádio:
* **Capacidade de I/O do ESP32:** `BLE_HS_IO_DISPLAY_ONLY`
* **Autenticação:** MITM (Man-in-the-Middle) e Bonding ativados.
* **Passkey (PIN de 6 dígitos):** Gerado aleatoriamente no boot via hardware RNG (`100000` a `999999`) e exibido no console Serial USB:
  ```cpp
  const uint32_t passkey = 100000U + (esp_random() % 900000U);
  NimBLEDevice::setSecurityPasskey(passkey);
  ```
* **Impacto no App:** O PIN é mostrado no Monitor Serial. O pareamento é iniciado pelo sistema operacional ao acessar a característica protegida. O app deve orientar o operador a consultar o Serial; não existe chave fixa de teste no firmware atual. O PIN muda após reinicializações, enquanto vínculos já estabelecidos podem continuar válidos.

### 1.4. Dicionário de Comandos Aceitos

Os comandos são enviados em texto simples (ASCII/UTF-8 maiúsculo ou minúsculo):

| Comando | Sinônimo | Condição no Firmware | Ação Executada |
| :--- | :--- | :--- | :--- |
| `START` | `INICIAR` | Robô `PARADO`, BLE conectado, ESC inicializada, `TEST=0`, sem falha e sem borda dupla. | Entra imediatamente em `SEARCH` no modo `AUTO` ou em `MANUAL` no modo manual. |
| `STOP` | `PARAR` | Qualquer estado operacional. | Solicita neutro, limpa falha travada e retorna a `PARADO`. Não interrompe uma gravação OTA já em andamento. |
| `S1` | `1` | Apenas quando `PARADO`. | Seleciona **Estratégia 1: Busca Circular** (giro contínuo no próprio eixo). |
| `S2` | `2` | Apenas quando `PARADO`. | Seleciona **Estratégia 2: Zigue-Zague** (alternância de giros e avanços). |
| `S3` | `3` | Apenas quando `PARADO`. | Seleciona **Estratégia 3: Agressivo** (busca mais rápida; ataque central usa 70% por padrão). |
| `MODE,AUTO` | - | Apenas quando `PARADO`. | Seleciona operação autônoma; a partida ainda exige `START`. |
| `MODE,MANUAL` | - | Apenas quando `PARADO`. | Seleciona controle manual; `START` habilita o controle imediatamente, sem contagem regressiva. |
| `DRIVE,<E>,<D>` | - | Apenas no estado `MANUAL`; cada valor entre -100 e 100. | Atualiza a velocidade desejada das rodas esquerda e direita. O firmware aplica o limite `MANUAL`. |
| `GETCFG,<CHAVE>` | - | Robô conectado. | Lê um parâmetro e recebe `CFG,<CHAVE>,<VALOR>` na característica Resposta. |
| `SET,<CHAVE>,<VALOR>` | - | Apenas quando `PARADO`, sem falha. | Valida e salva na NVS; responde `OK,CFG,...` ou `ERR,...`. |
| `RESETCFG` | - | Apenas quando `PARADO`, sem falha. | Restaura os valores padrão, modo `AUTO` e estratégia `S1`. |
| `STATUS` | - | Qualquer momento. | Solicita publicação imediata do status e recebe `OK,STATUS`. |

Uma resposta `OK` confirma que o firmware aceitou o comando. A interface ainda deve aguardar a característica Status para confirmar a mudança de estado; a conclusão da escrita GATT, sozinha, não confirma a ação do robô.

`DRIVE` é de alta frequência e não recebe uma notificação `OK` por pacote; o app deve enviá-lo somente após receber `MANUAL` no Status. A ausência desses comandos por 350 ms faz o firmware parar e retornar a `STOP`.

#### Respostas da característica Resposta

* Aceitação: `OK,START,SEARCH` (AUTO imediato), `OK,START,MANUAL` (manual imediato), `OK,STOP,STOP`, `OK,MODE,AUTO`, `OK,MODE,MANUAL`, `OK,STRAT,S1`–`S3`, `OK,STATUS`, `OK,CFG,<CHAVE>,<VALOR>` e `OK,RESETCFG`.
* Recusa de partida: `ERR,START,LINK`, `ERR,START,STATE`, `ERR,START,ESC`, `ERR,START,TEST` ou `ERR,START,EDGE`.
* Recusa de ajuste: `ERR,CFG,STATE`, `ERR,CFG,KEY`, `ERR,CFG,RANGE`, `ERR,CFG,FORMAT` ou `ERR,CFG,SAVE`. Alterações de modo e estratégia também podem retornar `ERR,MODE,STATE` e `ERR,STRAT,STATE`.
* Leitura: `CFG,<CHAVE>,<VALOR>`.

Um erro de `DRIVE` malformado retorna `ERR,CMD,UNKNOWN`; comandos `DRIVE` válidos não geram resposta individual para não sobrecarregar o canal de notificações.

### 1.5. Configuração remota de parâmetros

O firmware lê os valores padrão no primeiro boot, salva alterações na NVS do ESP32 e recarrega os valores ao reiniciar. `GETCFG,<CHAVE>` lê um parâmetro; o app deve consultar uma chave por vez e correlacionar `CFG,<CHAVE>,<VALOR>`. `SET,<CHAVE>,<VALOR>` altera um parâmetro somente com o robô em `STOP` e sem falha. Todos os limites são validados no firmware. Se o armazenamento NVS falhar, o firmware responde `ERR,CFG,SAVE`.

A característica Resposta armazena somente a resposta mais recente. Portanto, o app deve serializar comandos que esperam resposta: aguardar `CFG,...`, `OK,...` ou `ERR,...` antes de enviar o próximo `GETCFG` ou `SET`. Não envie várias consultas em paralelo, pois uma notificação posterior pode substituir uma resposta ainda não lida.

| Chave BLE | Variável | Padrão | Limite aceito |
| :--- | :--- | ---: | :--- |
| `TEST` | modo de teste (1 bloqueia os motores) | `1` | `0` ou `1` |
| `BLEFS` | parar quando o BLE desconectar | `1` | `0` ou `1` |
| `INVESQ` | inverter o sentido do motor esquerdo | `0` | `0` ou `1` |
| `INVDIR` | inverter o sentido do motor direito | `1` | `0` ou `1` |
| `EDGE` | nível lógico que indica borda | `1` (`HIGH`) | `0` ou `1` |
| `SEARCH` | velocidade de busca (%) | `26` | `0–100` |
| `ALIGN` | velocidade de alinhamento (%) | `29` | `0–100` |
| `ATTACK` | velocidade de ataque (%) | `50` | `0–100` |
| `AGG` | velocidade de ataque agressivo (%) | `70` | `0–100` |
| `ESCAPE` | velocidade de fuga (%) | `35` | `0–100` |
| `MANUAL` | limite de velocidade manual (%) | `100` | `10–100` |
| `RANGE` | alcance máximo de alvo (cm) | `95.0` | `20–150` |
| `MEMORY` | persistência após perder alvo | `270` | `0` = ilimitada; `1–999999999` ms |
| `SHK` | coeficiente Sharp | `10650.08` | `100–50000` |
| `SHP` | expoente Sharp | `-0.935` | `-1.5–-0.1` |
| `SHO` | offset Sharp (cm) | `-10.0` | `-50–50` |
| `RMIN` | recuo mínimo da borda (ms) | `180` | `50–1000` e ≤ `RMAX` |
| `RMAX` | recuo máximo da borda (ms) | `600` | `50–2000` e ≥ `RMIN` |
| `TURN` | duração do giro de fuga (ms) | `230` | `50–1000` |

Exemplos: `GETCFG,SEARCH` → `CFG,SEARCH,26`; `SET,SEARCH,30` → `OK,CFG,SEARCH,30`; `GETCFG,INVESQ` → `CFG,INVESQ,0`; `SET,INVDIR,0` → `OK,CFG,INVDIR,0`. `INVESQ` e `INVDIR` são independentes e aceitam somente `0` ou `1`. `RESETCFG` restaura os padrões e seleciona `AUTO`/`S1`. O app deve recarregar os valores ao conectar e refletir o valor confirmado pelo firmware, não apenas o valor digitado.

O modo de operação e a estratégia não são persistidos: após reiniciar o ESP32, ele retorna a `AUTO`/`S1`. Ao ajustar `RMIN` para um valor acima do `RMAX` atual, salve `RMAX` primeiro; o firmware rejeita combinações inválidas.

O app deve exigir confirmação explícita antes de desligar `TEST` ou `BLEFS`. `TEST=0` apenas habilita os motores; não inicia o robô. `BLEFS=0` permite que o robô autônomo continue após a perda do link. Em controle manual, um dead-man fixo de 350 ms continua ativo mesmo com `BLEFS=0`.

Pinos, PWM/frequência, neutro e limites elétricos da ESC, modo MIX e credenciais OTA permanecem no firmware por dependerem da montagem e calibração física. Não devem ser expostos como controles comuns do app.

### 1.6. Protocolo de Pacotes de Telemetria

Os pacotes foram projetados para ter no máximo 20 bytes, garantindo integridade mesmo no menor MTU do BLE (23 bytes):

#### A. Pacote de Status (`caracteristicaStatus`)
* **Formato:** `"%s,S%d,L%d%d%d%d,%c"` (o último campo é `A` ou `M`; exemplos: `"SEARCH,S1,L0000,A"` e `"MANUAL,S1,L0000,M"`)
* **Campos:**
  1. **Estado (`String`):**
     * `STOP`: Parado, canais da ESC em neutro.
     * `COUNT`: Estado legado de partida pendente; novas partidas não passam por esse estado.
     * `SEARCH`: Varrendo o dojo à procura do adversário.
     * `ATTACK`: Alvo avistado por um ou mais sensores Sharp; avançando/alinhando.
     * `EDGE`: Linha branca detectada; recuando para longe da borda, girando para o lado oposto e retomando a busca. Em `AUTO`, a detecção não deve parar os motores nem entrar em `FAULT`.
     * `MANUAL`: Controle manual ativo; depende de comandos recentes do app.
     * `FAULT`: Falha travada. Um comando `STOP` normal aparece como `STOP`, não `FAULT`.
     * `OTA`: Modo de atualização de firmware por Wi-Fi em andamento.
  2. **Estratégia Ativa (`S1`, `S2`, `S3`):**
     * `S1`: Circular | `S2`: Zigue-Zague | `S3`: Agressivo.
  3. **Flags dos Sensores de Borda (`L` seguido de 4 dígitos binários):**
     * Dígito 1: Borda Frente Esquerda (`FE` - D2)
     * Dígito 2: Borda Frente Direita (`FD` - D3)
     * Dígito 3: Borda Trás Esquerda (`TE` - D4)
     * Dígito 4: Borda Trás Direita (`TD` - D5)
     * `0` = Piso normal (preto) | `1` = Borda detectada (branco).
  4. **Modo de operação:** `A` = autônomo; `M` = manual.

Exemplos: `SEARCH,S1,L0000,A`, `MANUAL,S1,L0000,M` e `STOP,S2,L0000,A`.

O rótulo `OTA` é informativo: a atualização Wi-Fi bloqueia o loop principal, então o app não deve depender de notificações contínuas de progresso durante a gravação. A confirmação visual magenta é acionada diretamente pelo firmware.

#### B. Pacote de Sensores (`caracteristicaSensores`)
* **Formato:** `"%03d,%03d,%03d,%d%d%d%d"` (Exemplo: `"045,032,999,0000"`)
* **Campos:**
  1. `distEsq` (3 dígitos): Distância do Sharp Esquerdo (A0) em centímetros (`020` a `150`). `999` indica fora de alcance / sem alvo.
  2. `distCen` (3 dígitos): Distância do Sharp Central (A1) em cm (`020` a `150`).
  3. `distDir` (3 dígitos): Distância do Sharp Direito (A2) em cm (`020` a `150`).
  4. 4 dígitos binários correspondentes aos sensores TCRT5000 (`FE, FD, TE, TD`).

### 1.7. Regras Críticas de Comportamento e Segurança

1. **Fail-Safe BLE:** `BLEFS=1` para o robô quando o link cai em modo autônomo. `BLEFS=0` permite que a autonomia continue; no modo manual, o dead-man de 350 ms sempre para o robô se comandos `DRIVE` deixarem de chegar. RSSI é apenas diagnóstico, nunca garantia de segurança.
2. **Modo Teste:** `TEST=1` bloqueia o movimento e `START` retorna `ERR,START,TEST`. O app deve pedir confirmação destacada antes de enviar `SET,TEST,0`; ainda será necessário enviar `START` para mover.
3. **Sincronia do LED RGB:** O firmware atualiza um LED com cores específicas que o app deve espelhar na interface para feedback idêntico ao físico:
   * **Vermelho Piscante Rápido:** Falha travada (`FAULT`).
   * **Vermelho Piscante Lento:** BLE desconectado.
   * **Azul Contínuo:** Conectado e `PARADO`.
   * **Amarelo Piscante:** partida pendente (`COUNT`, legado).
   * **Verde Contínuo:** `BUSCANDO` ou `ATACANDO`.
   * **Ciano Contínuo:** Controle `MANUAL` ativo.
   * **Amarelo Contínuo:** `FUGINDO` da borda.
   * **Magenta:** Atualização `OTA`.

---

## 2. Arquitetura do Aplicativo Mobile

### 2.1. Escolha da Tecnologia: Flutter vs. React Native vs. Nativo

| Critério | **Flutter (Recomendado)** | React Native | Android Nativo (Kotlin) |
| :--- | :--- | :--- | :--- |
| **Biblioteca BLE** | `flutter_blue_plus` (BLE Central em Android/iOS) | `react-native-ble-plx` | Android BLE SDK Nativo |
| **Latência e UI** | Boa renderização para painel e gráficos | Boa, conforme implementação | Boa, conforme implementação |
| **Gráficos em Tempo Real** | Pacotes excelentes (`fl_chart`, CustomPainter) | `victory-native` / Canvas | MPAndroidChart |
| **Multiplataforma** | Alto reaproveitamento com ajustes e testes BLE por sistema operacional | Alto reaproveitamento com ajustes nativos | Apenas Android |

> **Decisão de Arquitetura:** Flutter com `flutter_blue_plus`. Fixe e teste uma versão do plugin no `pubspec.yaml`. O plugin faz a comunicação BLE; o pareamento e a entrada do PIN ficam a cargo do sistema operacional. Não solicite MTU 223 incondicionalmente: os pacotes cabem no MTU BLE padrão e `requestMtu` não é suportado em iOS pelo plugin.

### 2.2. Diagrama de Arquitetura de Software (Clean Architecture / BLoC)

```
+--------------------------------------------------------------------------+
|                            CAMADA DE APRESENTAÇÃO                        |
|   [Cockpit + Modes]      [Manual Control]           [Settings/Pairing]  |
|         |                          |                         |           |
|   (Remote STOP)          (Drive + Dead-man)          (Config / BLE)      |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
|                             CAMADA DE ESTADO                             |
|          [RobotStateCubit / Bloc]       [TelemetryStreamCubit]           |
|          - Emite: Conectado/Desconectado                                 |
|          - Emite: Estado, Modo, Estratégia, Alertas e Config             |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
|                             CAMADA DE DOMÍNIO                            |
|       Casos de Uso:                                                      |
|       - SendStopUseCase                  - SendStartUseCase               |
|       - SetOperationModeUseCase          - SetRobotConfigUseCase          |
|       - SendManualDriveUseCase            - ParseTelemetryDataUseCase     |
+--------------------------------------------------------------------------+
                                     |
                                     v
+--------------------------------------------------------------------------+
|                              CAMADA DE DADOS                             |
|       [SumoBleRepository]                                                |
|       - BleDeviceScanner                 - BleCharacteristicSubscriber   |
|       - BleSecurityManager               - TelemetryParsers              |
+--------------------------------------------------------------------------+
```

---

## 3. Design da Interface do Usuário (UI/UX)

O layout deve ser voltado para **uso em competição**: botões grandes, contraste elevado para visibilidade sob luz solar e separação visual entre áreas de controle crítico e monitoramento.

### 3.1. Tela 1: Radar de Conexão e Pareamento
* Lista de dispositivos filtrados pelo Service UUID `e7d80001-...` ou prefixo `SUMO`.
* Medidor de RSSI como indicação aproximada (limites configuráveis; não é um mecanismo de segurança).
* Instrução para consultar o Monitor Serial e concluir o pareamento no diálogo do sistema operacional. O app não possui campo para enviar o PIN ao firmware.

### 3.2. Tela 2: Cockpit Principal (Controle Operacional)

```
+-------------------------------------------------------+
|  SUMO-NANO-ESP32   [ -68 dBm 📶 ]   [ CONECTADO 🔵 ]  |
+-------------------------------------------------------+
|                                                       |
|    ESTADO DO ROBÔ:                                    |
|    +---------------------------------------------+    |
|    |               EM BUSCA (SEARCH)             |    |
|    +---------------------------------------------+    |
|                                                       |
|    MODO: [ AUTÔNOMO | MANUAL ]                         |
|    (modo só pode ser trocado com o robô parado)         |
|    ESTRATÉGIA AUTO:                                    |
|    [  S1: Circular  ]  ( S2: Zigue )  ( S3: Agress )  |
|    * Só selecionável com robô parado                  |
|                                                       |
|  +-------------------------------------------------+  |
|  |                                                 |  |
|  |                PARADA REMOTA (STOP)              |  |
|  |                     [ PARAR ]                   |  |
|  |                                                 |  |
|  +-------------------------------------------------+  |
|                                                       |
|  +-----------------------+ +-----------------------+  |
|  |     [ INICIAR ]       | |      [ STATUS ]       |  |
|  |  (AUTO: busca imediata) | |   (Forçar Leitura)    |  |
|  +-----------------------+ +-----------------------+  |
+-------------------------------------------------------+
```

### 3.3. Tela 3: Controle manual

* Dois eixos de comando entre -100 e 100 (acelerador `T` e direção `G`) convertidos pelo app em `E=clamp(T+G)` e `D=clamp(T-G)`, enviados em `DRIVE,<E>,<D>`. O firmware limita a velocidade pelo parâmetro `MANUAL` (padrão 100%).
* Manter pressionado um controle de habilitação (dead-man) enquanto dirige. O app envia um pacote `DRIVE` a cada 100 ms enquanto o controle está ativo; se os pacotes pararem por mais de 350 ms, o firmware põe os motores em neutro e retorna a `STOP`.
* A troca de modo exige `STOP`. `START` habilita AUTO ou MANUAL imediatamente, sem contagem regressiva. A detecção de qualquer sensor de borda no modo manual para os motores e entra em `FAULT`; a fuga automática de borda é executada somente em `AUTO`.
* Ao enviar o app para segundo plano, perder foco, liberar o dead-man ou tocar em `STOP`, parar de enviar comandos. O dead-man do firmware permanece como proteção independente do app.

### 3.4. Tela 4: Configuração

* Carregar as chaves conhecidas via `GETCFG,<CHAVE>` ao conectar; exibir valores recebidos do firmware e não presumir que a gravação foi aceita.
* Editar velocidades, alcances, calibração Sharp, polaridade de borda e tempos de manobra dentro dos limites publicados na seção 1.5. O grupo **Motores** oferece interruptores independentes para `INVESQ` (padrão `0`) e `INVDIR` (padrão `1`); ambos aceitam apenas `0` ou `1`.
* Para salvar, enviar `SET,<CHAVE>,<VALOR>` e aguardar `OK,CFG,...`. Em caso de `ERR`, manter o valor anterior e explicar o motivo.
* Bloquear edição quando o robô não estiver em `STOP`. A opção `TEST=0` precisa de confirmação destacada (“os motores poderão se mover após START”); `BLEFS=0` precisa confirmar que a autonomia continuará após desconexão.
* Disponibilizar `RESETCFG` com confirmação. O firmware restaura padrões e volta para `AUTO`/`S1`.

### 3.5. Tela 5: Dashboard de Telemetria e Sensores

```
+-------------------------------------------------------+
|                 TELEMETRIA DO RINGUE                  |
+-------------------------------------------------------+
|                                                       |
|               SENSORES SHARP (Distância)              |
|                                                       |
|          ESQUERDO         CENTRAL         DIREITO     |
|           [ 42 cm ]       [ 28 cm ]       [ --- ]     |
|             ||||             ||||||                   |
|                                                       |
|           VISUALIZAÇÃO DE BORDA (TCRT5000)            |
|                                                       |
|                  +-----------------+                  |
|          [FE:OK] |   F R E N T E   | [FD:OK]          |
|                  |                 |                  |
|                  |        ▲        |                  |
|                  |     [CHASSI]    |                  |
|                  |                 |                  |
|                  |     T R Á S     |                  |
|         [TE:LIN] |                 | [TD:OK]          |
|                  +-----------------+                  |
|                                                       |
|   Legenda: [OK] Preto (Dojo) | [LIN] Linha Branca      |
+-------------------------------------------------------+
```

---

## 4. Modelos e Parsers em Dart (Código de Referência)

Abaixo estão as classes completas prontas para inclusão em um projeto Flutter.

### 4.1. Constantes e estados (`ble_constants.dart`)

```dart
class BleConstants {
  static const String deviceName = "SUMO-NANO-ESP32";
  
  // UUIDs fornecidos no firmware SumoNanoESP32.ino
  static const String serviceUuid = "e7d80001-5401-478d-87a5-fc70d8c5e000";
  static const String charCommandUuid = "e7d80002-5401-478d-87a5-fc70d8c5e000";
  static const String charStatusUuid = "e7d80003-5401-478d-87a5-fc70d8c5e000";
  static const String charSensorsUuid = "e7d80004-5401-478d-87a5-fc70d8c5e000";
  static const String charResponseUuid = "e7d80005-5401-478d-87a5-fc70d8c5e000";
}

enum RobotState {
  stopped,     // STOP
  counting,    // COUNT legado (partida pendente em firmware anterior)
  searching,   // SEARCH
  attacking,   // ATTACK
  evading,     // EDGE (fuga da borda)
  manual,      // MANUAL
  fault,       // FAULT
  otaActive,   // OTA
  unknown
}

enum RobotStrategy {
  circular,    // S1
  zigZag,      // S2
  aggressive   // S3
}

enum OperationMode { automatic, manual }
```

### 4.2. Modelo e Parser de Status (`robot_status_model.dart`)

```dart
class RobotStatusModel {
  final RobotState state;
  final RobotStrategy strategy;
  final OperationMode mode;
  final bool borderFrontLeft;
  final bool borderFrontRight;
  final bool borderRearLeft;
  final bool borderRearRight;
  final DateTime timestamp;

  RobotStatusModel({
    required this.state,
    required this.strategy,
    required this.mode,
    required this.borderFrontLeft,
    required this.borderFrontRight,
    required this.borderRearLeft,
    required this.borderRearRight,
    required this.timestamp,
  });

  factory RobotStatusModel.fromRawString(String raw) {
    // Formato: "SEARCH,S1,L0000,A"; timestamp é a hora de recepção no celular.
    final parts = raw.trim().split(',');
    if (parts.length != 4) {
      throw FormatException("Pacote de status inválido: $raw");
    }

    final states = <String, RobotState>{
      'STOP': RobotState.stopped,
      'COUNT': RobotState.counting,
      'SEARCH': RobotState.searching,
      'ATTACK': RobotState.attacking,
      'EDGE': RobotState.evading,
      'MANUAL': RobotState.manual,
      'FAULT': RobotState.fault,
      'OTA': RobotState.otaActive,
    };
    final state = states[parts[0]];
    if (state == null) throw FormatException('Estado inválido: ${parts[0]}');

    final strategy = switch (parts[1]) {
      'S1' => RobotStrategy.circular,
      'S2' => RobotStrategy.zigZag,
      'S3' => RobotStrategy.aggressive,
      _ => throw FormatException('Estratégia inválida: ${parts[1]}'),
    };

    if (!RegExp(r'^L[01]{4}$').hasMatch(parts[2])) {
      throw FormatException('Flags de borda inválidas: ${parts[2]}');
    }
    final lines = parts[2].substring(1);
    final mode = switch (parts[3]) {
      'A' => OperationMode.automatic,
      'M' => OperationMode.manual,
      _ => throw FormatException('Modo inválido: ${parts[3]}'),
    };

    return RobotStatusModel(
      state: state,
      strategy: strategy,
      mode: mode,
      borderFrontLeft: lines[0] == '1',
      borderFrontRight: lines[1] == '1',
      borderRearLeft: lines[2] == '1',
      borderRearRight: lines[3] == '1',
      timestamp: DateTime.now(),
    );
  }
}
```

### 4.3. Modelo e Parser de Sensores (`robot_sensor_model.dart`)

```dart
class RobotSensorModel {
  final double? distanceLeftCm;    // null se 999 (fora do range)
  final double? distanceCenterCm;  // null se 999
  final double? distanceRightCm;   // null se 999
  final bool borderFrontLeft;
  final bool borderFrontRight;
  final bool borderRearLeft;
  final bool borderRearRight;
  final DateTime timestamp;

  RobotSensorModel({
    this.distanceLeftCm,
    this.distanceCenterCm,
    this.distanceRightCm,
    required this.borderFrontLeft,
    required this.borderFrontRight,
    required this.borderRearLeft,
    required this.borderRearRight,
    required this.timestamp,
  });

  factory RobotSensorModel.fromRawString(String raw) {
    // Formato: "045,032,999,0000"
    final parts = raw.trim().split(',');
    if (parts.length != 4 || !RegExp(r'^[01]{4}$').hasMatch(parts[3])) {
      throw FormatException("Pacote de sensores inválido: $raw");
    }

    double? parseDist(String s) {
      if (!RegExp(r'^\d{3}$').hasMatch(s)) {
        throw FormatException("Distância inválida: $s");
      }
      final val = int.parse(s);
      if (val == 999) return null;
      if (val < 20 || val > 150) {
        throw FormatException("Distância fora da faixa: $s");
      }
      return val.toDouble();
    }

    final dEsq = parseDist(parts[0]);
    final dCen = parseDist(parts[1]);
    final dDir = parseDist(parts[2]);

    final lines = parts[3];
    return RobotSensorModel(
      distanceLeftCm: dEsq,
      distanceCenterCm: dCen,
      distanceRightCm: dDir,
      borderFrontLeft: lines[0] == '1',
      borderFrontRight: lines[1] == '1',
      borderRearLeft: lines[2] == '1',
      borderRearRight: lines[3] == '1',
      timestamp: DateTime.now(),
    );
  }
}
```

### 4.4. Serviço de Conexão e Controle BLE (`sumo_ble_service.dart`)

```dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'ble_constants.dart';
import 'robot_status_model.dart';
import 'robot_sensor_model.dart';

class SumoBleService {
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _cmdChar;
  BluetoothCharacteristic? _statusChar;
  BluetoothCharacteristic? _sensorChar;
  BluetoothCharacteristic? _responseChar;
  StreamSubscription<List<int>>? _statusSub;
  StreamSubscription<List<int>>? _sensorSub;
  StreamSubscription<List<int>>? _responseSub;

  final _statusController = StreamController<RobotStatusModel>.broadcast();
  final _sensorController = StreamController<RobotSensorModel>.broadcast();
  final _responseController = StreamController<String>.broadcast();

  Stream<RobotStatusModel> get statusStream => _statusController.stream;
  Stream<RobotSensorModel> get sensorStream => _sensorController.stream;
  Stream<String> get responseStream => _responseController.stream;

  Future<void> connect(BluetoothDevice device) async {
    await disconnect();
    _connectedDevice = device;
    try {
      await device.connect(autoConnect: false);

      final services = await device.discoverServices();
      final targetService = services.firstWhere(
        (s) => s.uuid.toString() == BleConstants.serviceUuid,
        orElse: () => throw Exception("Serviço do Sumo não encontrado no dispositivo."),
      );

      for (var char in targetService.characteristics) {
        final uuidStr = char.uuid.toString();
        if (uuidStr == BleConstants.charCommandUuid) _cmdChar = char;
        if (uuidStr == BleConstants.charStatusUuid) _statusChar = char;
        if (uuidStr == BleConstants.charSensorsUuid) _sensorChar = char;
        if (uuidStr == BleConstants.charResponseUuid) _responseChar = char;
      }

      if (_cmdChar == null || _statusChar == null || _sensorChar == null ||
          _responseChar == null) {
        throw Exception("Características BLE necessárias não localizadas.");
      }

      // Criar listeners antes de ativar Notify evita perder a primeira mensagem.
      _statusSub = _statusChar!.onValueReceived.listen((value) {
        try {
          _statusController.add(RobotStatusModel.fromRawString(utf8.decode(value)));
        } catch (e, stack) {
          _statusController.addError(e, stack);
        }
      });
      _sensorSub = _sensorChar!.onValueReceived.listen((value) {
        try {
          _sensorController.add(RobotSensorModel.fromRawString(utf8.decode(value)));
        } catch (e, stack) {
          _sensorController.addError(e, stack);
        }
      });
      _responseSub = _responseChar!.onValueReceived.listen((value) {
        _responseController.add(utf8.decode(value));
      });

      await _statusChar!.setNotifyValue(true);
      await _sensorChar!.setNotifyValue(true);
      await _responseChar!.setNotifyValue(true);
    } catch (_) {
      await _statusSub?.cancel();
      await _sensorSub?.cancel();
      await _responseSub?.cancel();
      try { await device.disconnect(); } catch (_) {}
      _statusSub = _sensorSub = _responseSub = null;
      _connectedDevice = null;
      _cmdChar = _statusChar = _sensorChar = _responseChar = null;
      rethrow;
    }
  }

  Future<void> sendCommand(String command) async {
    final characteristic = _cmdChar;
    if (_connectedDevice?.isConnected != true || characteristic == null) {
      throw StateError("Robô não conectado.");
    }
    await characteristic.write(utf8.encode(command), withoutResponse: false);
  }

  Future<void> stop() => sendCommand("STOP");
  Future<void> start() => sendCommand("START");
  Future<void> setOperationMode(OperationMode mode) =>
      sendCommand(mode == OperationMode.automatic ? "MODE,AUTO" : "MODE,MANUAL");

  Future<void> sendDrive(int left, int right) {
    final e = left.clamp(-100, 100).toInt();
    final d = right.clamp(-100, 100).toInt();
    return sendCommand("DRIVE,$e,$d");
  }

  Future<void> setStrategy(RobotStrategy strategy) async {
    switch (strategy) {
      case RobotStrategy.circular: await sendCommand("S1"); break;
      case RobotStrategy.zigZag: await sendCommand("S2"); break;
      case RobotStrategy.aggressive: await sendCommand("S3"); break;
    }
  }

  Future<void> getConfig(String key) => sendCommand("GETCFG,$key");
  Future<void> setConfig(String key, String value) => sendCommand("SET,$key,$value");
  Future<void> resetConfig() => sendCommand("RESETCFG");

  Future<void> disconnect() async {
    await _statusSub?.cancel();
    await _sensorSub?.cancel();
    await _responseSub?.cancel();
    _statusSub = _sensorSub = _responseSub = null;
    try {
      await _connectedDevice?.disconnect();
    } finally {
      _connectedDevice = null;
      _cmdChar = _statusChar = _sensorChar = _responseChar = null;
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _statusController.close();
    await _sensorController.close();
    await _responseController.close();
  }
}
```

O método `write` confirma a escrita GATT, não a ação do firmware. O controller da tela deve correlacionar `responseStream` com `OK,...`/`ERR,...` e, para `START`, `STOP` e modos, esperar também pelo Status. Considere o status desatualizado após 1,5 s sem notificações. Durante operação manual, enviar `DRIVE` a cada 100 ms; parar o timer ao liberar o dead-man, desconectar ou pausar a tela. Não faça pedido de MTU: todos os comandos e respostas definidos aqui cabem no payload BLE padrão.

---

## 5. Módulo de Métricas e Registro Pós-Combate

O aplicativo deve possuir um módulo de persistência local (usando SQLite ou Isar DB) para armazenar os dados de cada luta.

### 5.1. Métricas estimadas durante a operação

1. **Taxa de detecção de adversário:** estimada pelo tempo com ao menos um Sharp entre 20 cm e `RANGE`, dividido pela duração do trecho autônomo. O valor de `RANGE` é ajustável.
2. **Tempo de resposta à borda:** estimativa desde a primeira notificação de uma flag de borda até a notificação de piso seguro. O firmware notifica mudanças de estado/flags sem esperar o ciclo de 500 ms, mas os timestamps continuam sendo de recepção no celular e incluem latência BLE. Não apresentar como medição de precisão de laboratório.
3. **Distribuição por sensor Sharp:** contar amostras válidas em cada sensor, respeitando que as leituras de distância são publicadas no ciclo de telemetria de 500 ms.
4. **Estabilidade BLE:** registrar RSSI amostrado pelo celular como diagnóstico, junto de desconexões e idade da última telemetria.

Os pacotes BLE não contêm relógio do ESP32. `DateTime.now()` no app registra o instante em que o celular recebeu a notificação; exportações devem nomear esse campo como `received_at` e não como horário exato da amostra.

### 5.2. Exportação de Dados

* Botão para gerar relatório em **CSV** ou **JSON** contendo `received_at`, estado, modo de operação, estratégia, distâncias Sharp, flags dos sensores de borda e RSSI quando disponível.
* Útil para revisar ajustes de `SHK`, `SHP`, `SHO`, alcance e sensores TCRT5000; guardar também a configuração lida pela característica Resposta.

---

## 6. Checklist de Implementação e Validação

### Fase 1: Camada BLE Básica
- [ ] Criar projeto Flutter com pacote `flutter_blue_plus`.
- [ ] Configurar permissões BLE por plataforma e versão do Android; no iOS declarar uso de Bluetooth em `Info.plist` (não solicitar permissão de localização para BLE no iOS).
- [ ] Implementar escaneamento filtrado por `BleConstants.serviceUuid`.
- [ ] Validar o pareamento e a entrada de PIN no diálogo do sistema em aparelhos Android e iOS reais.

### Fase 2: Comandos e Segurança
- [ ] Construir botão de parada remota **STOP** em destaque vermelho; não rotular como E-Stop físico.
- [ ] Adicionar botões **START** e seleção de estratégias (`S1`, `S2`, `S3`).
- [ ] Adicionar alternância `AUTO`/`MANUAL`, habilitada somente em `STOP`.
- [ ] Implementar controle manual com dead-man pressionado e envio `DRIVE` a cada 100 ms.
- [ ] Implementar tela de configuração, validação visual dos limites e confirmação para `TEST=0` e `BLEFS=0`.
- [ ] Correlacionar respostas `OK`/`ERR` com notificações de status; indicar telemetria desatualizada após 1,5 s.

### Fase 3: Dashboard e Gráficos de Sensores
- [ ] Implementar visualização dos 3 sensores de distância Sharp (barras horizontais ou radar com cone de visão).
- [ ] Implementar silhueta do robô com cantos iluminados para os 4 sensores de borda TCRT5000.
- [ ] Sincronizar indicador de cor de estado do app com as cores do LED RGB físico do robô.

### Fase 4: Testes de Ringue
- [ ] Testar corte de emergência pelo app a 1 m, 5 m e 10 m de distância.
- [ ] Simular queda de conexão BLE em modo autônomo com `BLEFS=1` e `BLEFS=0`.
- [ ] Verificar que o modo manual sempre para após 350 ms sem comando, inclusive com `BLEFS=0`.
- [ ] Verificar que qualquer borda no modo manual põe o robô em `FAULT` e neutraliza os motores.
- [ ] Confirmar a persistência de configuração após reinicialização e o comportamento de `RESETCFG`.
- [ ] Gravar log de telemetria durante um combate de teste com obstáculo simulado.

