// Adquisicion de deformacion con galga en puente completo
// ESP32 + ADS1115 (modo diferencial A0-A1, continuo, 250 SPS)
// Salida por serial: tiempo_us,cuentas

#include <Wire.h>
#include <Adafruit_ADS1X15.h>

Adafruit_ADS1115 ads;

const int PIN_SDA = 21;
const int PIN_SCL = 22;
const int PIN_RDY = 4;      // ALERT/RDY del ADS1115

volatile bool nuevoDato = false;
volatile int64_t tDato = 0;
portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;

// Se ejecuta cada vez que el ADS1115 termina una conversion
void IRAM_ATTR isrRdy() {
  portENTER_CRITICAL_ISR(&mux);
  tDato = esp_timer_get_time();   // tiempo en microsegundos
  nuevoDato = true;
  portEXIT_CRITICAL_ISR(&mux);
}

void setup() {
  Serial.setTxBufferSize(2048);
  Serial.begin(230400);

  Wire.begin(PIN_SDA, PIN_SCL);
  Wire.setClock(400000);          // I2C rapido (400 kHz)

  if (!ads.begin(0x48, &Wire)) {
    Serial.println("# ERROR: no se encontro el ADS1115");
    while (true) delay(1000);
  }
  Wire.setClock(400000);

  // Rango +-0.256 V -> 7.8125 uV por cuenta (la salida del puente es de pocos mV)
  ads.setGain(GAIN_SIXTEEN);
  // 250 muestras por segundo. Otras opciones: RATE_ADS1115_475SPS, RATE_ADS1115_860SPS
  ads.setDataRate(RATE_ADS1115_250SPS);

  pinMode(PIN_RDY, INPUT_PULLUP);
  attachInterrupt(digitalPinToInterrupt(PIN_RDY), isrRdy, FALLING);

  // Modo continuo, entrada diferencial A0 - A1
  ads.startADCReading(ADS1X15_REG_CONFIG_MUX_DIFF_0_1, true);

  Serial.println("# listo");
}

void loop() {
  if (nuevoDato) {
    portENTER_CRITICAL(&mux);
    int64_t t = tDato;
    nuevoDato = false;
    portEXIT_CRITICAL(&mux);

    int16_t cuentas = ads.getLastConversionResults();
    Serial.printf("%lld,%d\n", (long long)t, cuentas);
  }
}
