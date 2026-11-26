/*
 * TESTE DE COMPONENTES - Robo Sumo (Arduino Nano ESP32)
 * ------------------------------------------------------
 * Placa: "Arduino Nano ESP32" (pacote "Arduino ESP32 Boards").
 * Abra o Monitor Serial a 115200 baud. Digite o número do teste e Enter.
 * Nos testes contínuos, envie qualquer tecla para voltar ao menu.
 *
 * Não precisa de nenhuma biblioteca externa (o OLED é testado com Wire puro).
 *
 * !!! O Nano ESP32 trabalha com 3,3 V e os pinos NÃO aceitam 5 V !!!
 *  - ECHO do HC-SR04 sai com 5 V -> use divisor (ex.: 1k em série + 2k para GND).
 *  - Sensores IR alimentados com 5 V mandam 5 V no DO -> alimente-os com 3,3 V.
 *  - Divisor da bateria: a tensão no pino tem que ficar abaixo de 3,3 V
 *    com a bateria cheia (12,6 V). Ex.: 10k + 2,2k -> 2,27 V.
 *
 * Os pinos usam os nomes D0..D13 / A0..A7, então funcionam com qualquer
 * opção em Ferramentas > Pin Numbering.
 * Confira os pinos abaixo; use o teste 8 para descobrir a fiação.
 */

#include <Wire.h>

// ================= CONFIGURAÇÃO DE PINOS =================
// Ponte H L298N (no ESP32 qualquer pino faz PWM)
const uint8_t PIN_ENA = D5;
const uint8_t PIN_IN1 = D6;
const uint8_t PIN_IN2 = D7;
const uint8_t PIN_IN3 = D8;
const uint8_t PIN_IN4 = D9;
const uint8_t PIN_ENB = D10;

// Sensores IR (FC-03 / MH-Sensor) - saída digital DO
const uint8_t PIN_IR_FRENTE = D2;
const uint8_t PIN_IR_TRAS   = D3;

// LEDs
const uint8_t PIN_LED_1 = D4;
const uint8_t PIN_LED_2 = D13;   // D13 também é o LED da placa

// HC-SR04
const uint8_t PIN_TRIG = D12;
const uint8_t PIN_ECHO = D11;

// Divisor de tensão da bateria
const uint8_t PIN_BATERIA = A7;
const float R_SUPERIOR = 10000.0;  // resistor ligado ao + da bateria (ohms)
const float R_INFERIOR = 2200.0;   // resistor ligado ao GND (ohms)

// OLED I2C: SDA = A4, SCL = A5 (padrão do Nano ESP32)
// ==========================================================

const uint8_t VELOCIDADE_TESTE = 180;  // PWM 0-255 nos testes de motor
const uint8_t PINOS_ANALOGICOS[] = { A0, A1, A2, A3, A4, A5, A6, A7 };

void configurarPinos();

// ---------- utilidades ----------
bool teclaPressionada() {
  if (Serial.available()) {
    while (Serial.available()) Serial.read();
    return true;
  }
  return false;
}

// Espera ms milissegundos, mas sai antes se o usuário apertar uma tecla
bool esperar(unsigned long ms) {
  unsigned long t0 = millis();
  while (millis() - t0 < ms) {
    if (teclaPressionada()) return true;
    delay(1);
  }
  return false;
}

// ---------- motores ----------
void motorA(int vel) {  // vel: -255..255
  digitalWrite(PIN_IN1, vel > 0 ? HIGH : LOW);
  digitalWrite(PIN_IN2, vel < 0 ? HIGH : LOW);
  analogWrite(PIN_ENA, abs(vel));
}
void motorB(int vel) {
  digitalWrite(PIN_IN3, vel > 0 ? HIGH : LOW);
  digitalWrite(PIN_IN4, vel < 0 ? HIGH : LOW);
  analogWrite(PIN_ENB, abs(vel));
}
void pararMotores() { motorA(0); motorB(0); }

void testeMotores() {
  Serial.println("\n== TESTE DE MOTORES ==");
  Serial.println("ATENCAO: levante o robo (rodas fora do chao)!");
  Serial.println("Comeca em 3 s... (tecla cancela)");
  if (esperar(3000)) return;

  struct Passo { const char* nome; int a; int b; };
  const int v = VELOCIDADE_TESTE;
  const Passo passos[] = {
    { "Motor A (OUT1/OUT2) para FRENTE",  v,  0 },
    { "Motor A (OUT1/OUT2) para TRAS",   -v,  0 },
    { "Motor B (OUT3/OUT4) para FRENTE",  0,  v },
    { "Motor B (OUT3/OUT4) para TRAS",    0, -v },
    { "Ambos FRENTE",                     v,  v },
    { "Ambos TRAS",                      -v, -v },
    { "Girar no eixo (A frente, B tras)", v, -v },
  };
  for (const Passo &p : passos) {
    Serial.println(p.nome);
    motorA(p.a); motorB(p.b);
    bool cancel = esperar(1500);
    pararMotores();
    if (cancel || esperar(500)) { Serial.println("Cancelado."); return; }
  }

  Serial.println("Rampa de PWM (ambos frente) 0 -> 255");
  for (int pwm = 0; pwm <= 255; pwm += 5) {
    motorA(pwm); motorB(pwm);
    Serial.printf("PWM %d\n", pwm);
    if (esperar(80)) break;
  }
  pararMotores();
  Serial.println("Anote em que PWM as rodas comecam a girar (zona morta).");
  Serial.println("Se algum lado girou invertido, troque os fios do motor ou IN1<->IN2 / IN3<->IN4.");
  Serial.println("Obs.: o jumper de ENA/ENB na L298N precisa estar REMOVIDO para o PWM funcionar.");
}

// ---------- LEDs ----------
void testeLeds() {
  Serial.println("\n== TESTE DE LEDs == (tecla para sair)");
  while (true) {
    Serial.println("LED 1 aceso");
    digitalWrite(PIN_LED_1, HIGH); digitalWrite(PIN_LED_2, LOW);
    if (esperar(700)) break;
    Serial.println("LED 2 aceso");
    digitalWrite(PIN_LED_1, LOW); digitalWrite(PIN_LED_2, HIGH);
    if (esperar(700)) break;
  }
  digitalWrite(PIN_LED_1, LOW); digitalWrite(PIN_LED_2, LOW);
}

// ---------- sensores IR ----------
void testeIR() {
  Serial.println("\n== TESTE SENSORES IR == (tecla para sair)");
  Serial.println("Passe o sensor sobre preto/branco. Ajuste o trimpot azul se nao mudar.");
  Serial.println("Os LEDs do robo espelham os sensores.");
  while (!teclaPressionada()) {
    int f = digitalRead(PIN_IR_FRENTE);
    int t = digitalRead(PIN_IR_TRAS);
    digitalWrite(PIN_LED_1, f ? LOW : HIGH);  // esses módulos vão a LOW quando detectam
    digitalWrite(PIN_LED_2, t ? LOW : HIGH);
    Serial.printf("IR frente: %s   IR tras: %s\n", f ? "HIGH" : "LOW ", t ? "HIGH" : "LOW ");
    delay(150);
  }
  digitalWrite(PIN_LED_1, LOW); digitalWrite(PIN_LED_2, LOW);
}

// ---------- ultrassônico ----------
float lerDistanciaCm() {
  digitalWrite(PIN_TRIG, LOW);  delayMicroseconds(2);
  digitalWrite(PIN_TRIG, HIGH); delayMicroseconds(10);
  digitalWrite(PIN_TRIG, LOW);
  unsigned long dur = pulseIn(PIN_ECHO, HIGH, 30000UL);  // ~5 m max
  if (dur == 0) return -1;
  return dur / 58.0;
}

void testeUltrassom() {
  Serial.println("\n== TESTE HC-SR04 == (TRIG=D12, ECHO=D11) (tecla para sair)");
  int falhas = 0;
  while (!teclaPressionada()) {
    float d = lerDistanciaCm();
    if (d < 0) {
      Serial.println("Sem eco (fora de alcance ou fiacao TRIG/ECHO/VCC errada)");
      if (++falhas == 10)
        Serial.println("Dica: o HC-SR04 precisa de 5 V no VCC; com 3,3 V costuma nao responder.");
    } else {
      falhas = 0;
      Serial.printf("Distancia: %6.1f cm  ", d);
      int barras = constrain((int)(d / 5), 0, 40);
      for (int i = 0; i < barras; i++) Serial.print('#');
      Serial.println();
    }
    delay(100);
  }
}

// ---------- OLED (SSD1306 sem biblioteca) ----------
uint8_t enderecoOled = 0;

void oledCmd(uint8_t c) {
  Wire.beginTransmission(enderecoOled);
  Wire.write(0x00); Wire.write(c);
  Wire.endTransmission();
}

void oledPreencher(uint8_t (*padrao)(uint16_t)) {
  oledCmd(0x21); oledCmd(0); oledCmd(127);  // colunas
  oledCmd(0x22); oledCmd(0); oledCmd(7);    // páginas
  for (uint16_t i = 0; i < 1024; i += 16) {
    Wire.beginTransmission(enderecoOled);
    Wire.write(0x40);
    for (uint8_t j = 0; j < 16; j++) Wire.write(padrao(i + j));
    Wire.endTransmission();
  }
}
uint8_t padraoCheio(uint16_t)     { return 0xFF; }
uint8_t padraoVazio(uint16_t)     { return 0x00; }
uint8_t padraoXadrez(uint16_t i)  { return ((i / 8) % 2) ? 0xF0 : 0x0F; }
uint8_t padraoListras(uint16_t i) { return (i % 2) ? 0xFF : 0x00; }

void testeOled() {
  Serial.println("\n== TESTE OLED / I2C ==");
  Serial.println("Varrendo barramento I2C (SDA=A4, SCL=A5)...");
  enderecoOled = 0;
  int achados = 0;
  for (uint8_t a = 1; a < 127; a++) {
    Wire.beginTransmission(a);
    if (Wire.endTransmission() == 0) {
      Serial.printf("  Dispositivo em 0x%02X\n", a);
      achados++;
      if (a == 0x3C || a == 0x3D) enderecoOled = a;
    }
  }
  if (achados == 0) {
    Serial.println("Nenhum dispositivo! Confira VCC/GND e se SDA/SCL nao estao trocados.");
    return;
  }
  if (!enderecoOled) {
    Serial.println("Nenhum OLED em 0x3C/0x3D.");
    return;
  }

  const uint8_t init[] = {
    0xAE, 0xD5, 0x80, 0xA8, 0x3F, 0xD3, 0x00, 0x40, 0x8D, 0x14,
    0x20, 0x00, 0xA1, 0xC8, 0xDA, 0x12, 0x81, 0xCF, 0xD9, 0xF1,
    0xDB, 0x40, 0xA4, 0xA6, 0xAF
  };
  for (uint8_t c : init) oledCmd(c);

  bool cancel = false;
  Serial.println("Tela toda acesa");
  oledPreencher(padraoCheio);
  cancel = esperar(1500);
  if (!cancel) { Serial.println("Xadrez");            oledPreencher(padraoXadrez);  cancel = esperar(1500); }
  if (!cancel) { Serial.println("Listras verticais"); oledPreencher(padraoListras); cancel = esperar(1500); }
  if (!cancel) { Serial.println("Invertido");         oledCmd(0xA7);                esperar(1500); }

  oledCmd(0xA6);
  oledPreencher(padraoVazio);
  Serial.println("Se apareceu so metade/lixo, o display pode ser 128x32 ou SH1106 (1.3\").");
}

// ---------- bateria ----------
float lerBateria() {
  uint32_t soma = 0;
  for (int i = 0; i < 16; i++) soma += analogReadMilliVolts(PIN_BATERIA);  // já calibrado
  float vPino = (soma / 16.0) / 1000.0;
  return vPino * (R_SUPERIOR + R_INFERIOR) / R_INFERIOR;
}

void testeBateria() {
  Serial.println("\n== TESTE BATERIA == (tecla para sair)");
  Serial.println("Compare com um multimetro e ajuste R_SUPERIOR/R_INFERIOR se preciso.");
  Serial.println("3x 18650: ~12.6 V cheia, ~11.1 V nominal, <9.9 V recarregar.");
  while (!teclaPressionada()) {
    uint32_t mv = analogReadMilliVolts(PIN_BATERIA);
    Serial.printf("Pino A7: %4lu mV   Bateria: %5.2f V\n", (unsigned long)mv, lerBateria());
    if (mv > 3100) Serial.println("  CUIDADO: tensao no pino perto de 3,3 V! Divisor errado.");
    delay(500);
  }
}

// ---------- monitor de pinos (para descobrir a fiação) ----------
void monitorPinos() {
  Serial.println("\n== MONITOR DE PINOS == (tecla para sair)");
  Serial.println("Pinos de motor e TRIG ficam como saida; os demais sao lidos.");
  Serial.println("Mexa em um sensor e veja qual pino muda.");
  const uint8_t dig[] = { D2, D3, D4, D11, D13 };
  const char*   nom[] = { "D2", "D3", "D4", "D11", "D13" };
  for (uint8_t p : dig) pinMode(p, INPUT);
  while (!teclaPressionada()) {
    for (int i = 0; i < 5; i++) Serial.printf("%s=%d  ", nom[i], digitalRead(dig[i]));
    Serial.print("| ");
    for (int a = 0; a < 8; a++) Serial.printf("A%d=%4d ", a, analogRead(PINOS_ANALOGICOS[a]));
    Serial.println();
    delay(250);
  }
  configurarPinos();
}

// ---------- teste rápido de tudo ----------
void testeTudo() {
  Serial.println("\n== TESTE RAPIDO (sem motores) ==");
  testeOled();
  digitalWrite(PIN_LED_1, HIGH); digitalWrite(PIN_LED_2, HIGH); delay(500);
  digitalWrite(PIN_LED_1, LOW);  digitalWrite(PIN_LED_2, LOW);
  Serial.printf("IR frente: %d\n", digitalRead(PIN_IR_FRENTE));
  Serial.printf("IR tras:   %d\n", digitalRead(PIN_IR_TRAS));
  float d = lerDistanciaCm();
  if (d < 0) Serial.println("Ultrassom: sem eco");
  else       Serial.printf("Ultrassom: %.1f cm\n", d);
  Serial.printf("Bateria:   %.2f V\n", lerBateria());
}

// ---------- setup / menu ----------
void configurarPinos() {
  pinMode(PIN_ENA, OUTPUT); pinMode(PIN_ENB, OUTPUT);
  pinMode(PIN_IN1, OUTPUT); pinMode(PIN_IN2, OUTPUT);
  pinMode(PIN_IN3, OUTPUT); pinMode(PIN_IN4, OUTPUT);
  pinMode(PIN_LED_1, OUTPUT); pinMode(PIN_LED_2, OUTPUT);
  pinMode(PIN_IR_FRENTE, INPUT); pinMode(PIN_IR_TRAS, INPUT);
  pinMode(PIN_TRIG, OUTPUT); pinMode(PIN_ECHO, INPUT);
  pararMotores();
}

void menu() {
  Serial.println("\n================ MENU ================");
  Serial.println(" 1 - LEDs");
  Serial.println(" 2 - Sensores IR");
  Serial.println(" 3 - Ultrassonico HC-SR04");
  Serial.println(" 4 - OLED / varredura I2C");
  Serial.println(" 5 - Motores (levante o robo!)");
  Serial.println(" 6 - Tensao da bateria");
  Serial.println(" 7 - Teste rapido (tudo menos motores)");
  Serial.println(" 8 - Monitor de pinos (descobrir fiacao)");
  Serial.println("======================================");
}

void setup() {
  configurarPinos();
  analogReadResolution(12);
  Serial.begin(115200);
  // USB nativo: espera o Monitor Serial abrir (até 3 s)
  unsigned long t0 = millis();
  while (!Serial && millis() - t0 < 3000) delay(10);
  Wire.begin();  // A4/A5
  Serial.println("\nRobo Sumo - teste de componentes (Nano ESP32)");
  menu();
}

void loop() {
  if (!Serial.available()) { delay(5); return; }
  char c = Serial.read();
  delay(20);
  while (Serial.available()) Serial.read();  // descarta \r\n

  switch (c) {
    case '1': testeLeds(); break;
    case '2': testeIR(); break;
    case '3': testeUltrassom(); break;
    case '4': testeOled(); break;
    case '5': testeMotores(); break;
    case '6': testeBateria(); break;
    case '7': testeTudo(); break;
    case '8': monitorPinos(); break;
    default: return;
  }
  pararMotores();
  menu();
}
