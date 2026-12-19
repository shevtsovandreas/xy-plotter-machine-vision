#pragma region Include

#include <Arduino.h>                                                            // Library for arduino
#include <SPI.h>                                                                // Library for spi
#include <Ethernet.h>                                                           // Library for tcp
#include <cstring>                                                              // Library for copy memory

#pragma endregion

#pragma region Communication

// ===== W5500 pins =====
static const int PIN_W5500_SCK = 18;                                            // Clock impulse
static const int PIN_W5500_MISO = 19;                                           // Slave(W5500) -> Master(Esp32) // Master In Slave Out
static const int PIN_W5500_MOSI = 23;                                           // Master(Esp32) -> Slave(W5500) // Master Out Slave In
static const int PIN_W5500_CS = 5;                                              // Device select

// ===== Network settings =====
static const uint16_t TCP_PORT = 2001;                                          // Esp port number (Esp-server, Plc-client)
byte mac[] = {0x02, 0x00, 0x00, 0x00, 0x00, 0x10};                              // Array of bytes (Local Mac Esp32 creation)
IPAddress espIp(192, 168, 0, 154);                                              // Ip addres of Esp32

EthernetServer server(TCP_PORT);                                                // Created server object
EthernetClient client;                                                          // Created client object

#pragma endregion

#pragma region Data

class R_TRIG                                                                    // Rising-edge detector
{
private:
    bool prev = false;

public:
    bool Q = false;

    void update(bool CLK)
    {
        Q = CLK && !prev;
        prev = CLK;
    }
};
class F_TRIG                                                                    // Falling-edge detector
{
private:
    bool prev = false;

public:
    bool Q = false;

    void update(bool CLK)
    {
        Q = !CLK && prev;
        prev = CLK;
    }
};
class CHANGE_DIR_MAN                                                            // Manual direction change detector
{
private:
    uint8_t prev = 0;

public:
    bool Q = false;
    uint8_t dir;

    void update(bool dir1, bool dir2, bool dir3, bool dir4)
    {
      dir = 0;
      if (dir1) dir |= (1 << 0);
      if (dir2) dir |= (1 << 1);
      if (dir3) dir |= (1 << 2);
      if (dir4) dir |= (1 << 3);

      Q = (dir != prev);
      prev = dir;
    }
};

R_TRIG rtrig_manual, rtrig_homing, rtrig_stop, rtrig_estop;                     // Rising-edge detectors for manual mode and homing
R_TRIG rtrig_clean, rtrig_target, rtrig_manual_jog;
R_TRIG rtrig_homed;
CHANGE_DIR_MAN rtrig_dir_change;                                                // Manual movement direction change detector

static const int steps_per_mm = 80;                                             // Motor steps per millimeter
static const int RCV_SIZE = 30, SEND_SIZE = 28;                                 // Receive and transmit packet sizes in bytes
static const int bufferSize = 256;                                              // Maximum number of points in circular buffer
static const uint32_t penDnPulse_micsec = 1100;                                 // Servo pulse width for pen-down position
static const uint32_t penUpPulse_micsec = 1600;                                 // Servo pulse width for pen-up position
static const uint32_t PEN_MOVE_TIME_MS = 300;                                   // Time required for pen position change

const uint32_t TIMER_FREQ = 1000000;                                            // Hardware timer frequency in Hz
const int MOV_EN_PIN = 27;                                                      // Stepper driver enable output
const int PULSE_PEN_PIN = 4;                                                    // Pen servo PWM output
const int PULSE_X_PIN = 21;                                                     // X-axis step pulse output
const int PULSE_Y_PIN = 25;                                                     // Y-axis step pulse output
const int DIR_X_PIN = 22;                                                       // X-axis direction output
const int DIR_Y_PIN = 26;                                                       // Y-axis direction output

const int X_HOME_PIN = 33;                                                      // X-axis home switch input, NC contact to GND with internal pull-up
const int Y_HOME_PIN = 32;                                                      // Y-axis home switch input, NC contact to GND with internal pull-up
const int X_LIMIT_PIN = 14;                                                     // X-axis positive limit switch input, NC contact to GND with internal pull-up
const int Y_LIMIT_PIN = 13;                                                     // Y-axis positive limit switch input, NC contact to GND with internal pull-up

bool esp_stop, esp_estop, esp_automode, esp_pause, esp_move, esp_penDn, esp_home, esp_going_home, esp_clean;
bool esp_manual, esp_man_pen_dn, esp_man_move_x_pos, esp_man_move_x_neg, esp_man_move_y_pos, esp_man_move_y_neg;
bool esp_target_move, esp_target_pen_dn;
bool zsw_rdyForNextPnt, zsw_rdyForEnabled, zsw_enabled, zsw_off1, zsw_off2, zsw_penDn, zsw_rdyContinueDrw, zsw_rdyStartNewDrw, zsw_actDrwingProcc;
bool plc_bit_stop, plc_bit_estop, plc_bit_automode, plc_bit_move, plc_bit_go_home, plc_bit_clean;
bool plc_bit_man_pen_dn, plc_bit_man_move_x_pos, plc_bit_man_move_x_neg, plc_bit_man_move_y_pos, plc_bit_man_move_y_neg;
bool plc_bit_move_to_target, plc_bit_target_pen_dn;
volatile bool one_move_permit;
bool drw_finished;
bool drawingActive = false;
bool penChanging;
bool move_interrupted = false;
bool targetMovePending = false;
bool autoHomeRequested = false;
int32_t stopped_x = 0, stopped_y = 0;

uint16_t transient_error_code = 0;
uint32_t transient_error_start = 0;

const uint32_t TRANSIENT_ERROR_TIME_MS = 500;
const uint16_t ERR_NONE               = 0;
const uint16_t ERR_BUFFER_CLEANED     = 1000;   // LOW
const uint16_t ERR_X_LIMIT_REACHED    = 2000;   // MEDIUM
const uint16_t ERR_Y_LIMIT_REACHED    = 2001;   // MEDIUM
const uint16_t ERR_ESTOP_ACTIVE       = 3000;   // HIGH
const uint16_t ERR_MOTION_INTERRUPTED = 3001;   // HIGH

portMUX_TYPE timerMux = portMUX_INITIALIZER_UNLOCKED;                           // Synchronization lock for shared ISR data
volatile bool x_home_reached = 0, y_home_reached = 0;                           // Home switch states
volatile bool x_limit_reached = 0, y_limit_reached = 0;                         // Positive limit switch states
volatile int32_t steps_done_main = 0, steps_done_not_main = 0;                  // Step counters for main and secondary axes
volatile int32_t steps_main_total = 0, steps_not_main_total = 0;
volatile int32_t bres_debt = 0, dist_made = 0, dist_debt = 0;                   // Bresenham interpolation variables
volatile int32_t step_period_micsec = 0, micsec_gone = 0;                       // Step timing variables
volatile int32_t step_coord_x = 0, step_coord_y = 0;                            // Current X and Y positions in steps
volatile bool stepPulseHigh_X = 0, stepPulseHigh_Y = 0;                         // Indicates active 10 µs step pulses
volatile bool axis_x_main = 0;                                                  // True when X is the main interpolation axis
volatile uint8_t dirSettleTicks = 0;                                            // Delay after direction change before step generation
volatile bool autoMoveDone = false;                                             // Automatic movement completion flag
volatile bool targetMoveDone = false;                                           // Target movement completion flag

uint16_t swap16(uint16_t v)                                                     // Swap high and low bytes of a 16-bit value
  {
    return (v >> 8) | (v << 8);
  }

struct receive                                                                  // Data received from PLC
{
  uint16_t stw;                                                                 // Control word
  uint16_t pointflags;                                                          // Point flags: end of contour, pen state and end of drawing
  uint16_t contournum;                                                          // Contour number
  uint16_t pointnum;                                                            // Point number
  uint16_t speed;                                                               // Movement speed
  uint16_t coord_x;                                                             // Target X coordinate
  uint16_t coord_y;                                                             // Target Y coordinate
  uint16_t man_move_speed;                                                      // Manual movement speed
  uint16_t target_x;                                                            // Target X coordinate
  uint16_t target_y;                                                            // Target Y coordinate
  uint16_t target_move_speed;                                                   // Target movement speed
  uint16_t magic, sequence, targetId, crc;
};
receive plccmd;

struct ResponseFrame                                                                     // Data sent to PLC
{
  uint16_t zsw;                                                                 // Status word
  uint16_t numexpected;                                                         // Next expected point number
  uint16_t lastconrcvd;                                                         // Last contour received
  uint16_t lastcontdone;                                                        // Last contour completed
  uint16_t currpoint;                                                           // Current point being processed
  uint16_t coord_x;                                                             // Current pen X coordinate
  uint16_t coord_y;                                                             // Current pen Y coordinate
  uint16_t pointsInBuffer;                                                      // Number of points currently stored in buffer
  uint16_t errorCode;                                                           // ESP32 error code
  uint8_t  drawingState;                                                        // Drawing result // 0 idle, 1 running, 2 aborted, 3 completed
  uint8_t motion;
  uint16_t targetId, sequence, magic, crc;
};
ResponseFrame responsetoplc;
static_assert(sizeof(receive) == RCV_SIZE && sizeof(ResponseFrame) == SEND_SIZE, "V6 wire layout");

constexpr uint32_t LINK_US = 400000;
constexpr uint8_t W5500_ESTABLISHED = 0x17;  // Sn_SR via EthernetClient::status()
uint32_t tcpAcceptedUs = 0;
volatile uint32_t lastGoodUs;
volatile bool tripped = true, blocked = false;
bool haveSequence = false, referenced = false, accepted = false, complete = false;
uint16_t sequenceSeen = 0, acceptedId = 0;
receive fixedCommand{};

uint16_t crc16(const void *data, size_t len)
{
  const auto *p = static_cast<const uint8_t *>(data);
  uint16_t crc = 0xffff;
  while (len--) {
    crc ^= *p++;
    for (int bit = 0; bit < 8; ++bit)
      crc = (crc & 1) ? (crc >> 1) ^ 0xa001 : crc >> 1;
  }
  return crc;
}

struct pointdata                                                                // Point data stored in circular buffer
{
  uint16_t contournum;                                                          // Contour number
  uint16_t pointnum;                                                            // Point number
  uint16_t speed_mm_min;                                                        // Movement speed in mm/min
  uint16_t coord_x;                                                             // Target X coordinate
  uint16_t coord_y;                                                             // Target Y coordinate
  uint16_t pointflags;                                                          // Point flags: end of contour, pen state and end of drawing
};
pointdata buffer[bufferSize];
uint16_t writeIndex, readIndex, pointsInBuffer;

#pragma endregion

#pragma region Functions

void printBytes(const uint8_t *data, size_t len)                                // Print bytes
{
  for (size_t i = 0; i < len; i++)
  {
    if (data[i] < 16)
      Serial.print("0");
      Serial.print(data[i], HEX);
      Serial.print(" ");
  }
  Serial.println();
}

bool readStableInput(int pin)                                                   // Input filter
{
  bool first = digitalRead(pin);
  delayMicroseconds(100);
  bool second = digitalRead(pin);
  delayMicroseconds(100);
  bool third = digitalRead(pin);

  return (first == second && second == third) ? first : digitalRead(pin);
}

bool readCommand()
{
  receive cmd{};
  if (client.read(reinterpret_cast<uint8_t *>(&cmd), RCV_SIZE) != RCV_SIZE ||
      cmd.magic != 0x5636 || cmd.crc != crc16(&cmd, RCV_SIZE-2) ||
      (haveSequence && cmd.sequence != uint16_t(sequenceSeen+1))) return false;
  haveSequence = true;
  sequenceSeen = cmd.sequence;
  plccmd = cmd;
  return true;
}

void decodeContrWord()                                                          // Control word check
{
  plc_bit_stop = (plccmd.stw >> 0) & 1;                                         // Bit0, if receive 0 - stop active
  plc_bit_estop = (plccmd.stw >> 1) & 1;                                        // Bit1, if receive 0 - estop active
  plc_bit_automode = (plccmd.stw >> 2) & 1;                                     // Bit2, if receive 1 - auto mode
  plc_bit_move = (plccmd.stw >> 3) & 1;                                         // Bit3, if receive 1 - start move
  plc_bit_go_home = (plccmd.stw >> 4) & 1;                                      // Bit4, if receive 1 - go home
  plc_bit_clean = (plccmd.stw >> 5) & 1;                                        // Bit5, if receive 1 - clean buffer
  plc_bit_man_pen_dn = (plccmd.stw >> 6) & 1;                                   // Bit6, if receive 1 - man pen dn
  plc_bit_man_move_x_pos = (plccmd.stw >> 7) & 1;                               // Bit7, if receive 1 - man go x pos
  plc_bit_man_move_x_neg = (plccmd.stw >> 8) & 1;                               // Bit8, if receive 1 - man go x neg
  plc_bit_man_move_y_pos = (plccmd.stw >> 9) & 1;                               // Bit9, if receive 1 - man go y pos
  plc_bit_man_move_y_neg = (plccmd.stw >> 10) & 1;                              // Bit10, if receive 1 - man go y neg
  plc_bit_move_to_target = (plccmd.stw >> 11) & 1;                              // Bit11, if receive 1 - start move to target
  plc_bit_target_pen_dn = (plccmd.stw >> 12) & 1;                               // Bit12, if receive 1 - pen dn during target move

  esp_stop = !plc_bit_stop;                                                     // Stop state
  esp_estop = !plc_bit_estop;                                                   // Emergency stop state
  esp_move = !esp_stop && !esp_estop && plc_bit_move;                           // Motion allowed
  esp_pause = esp_stop && !esp_estop;                                           // Pause state
  esp_clean = esp_stop && plc_bit_clean;                                        // Buffer clear request
  esp_automode = esp_move && plc_bit_automode;                                  // Automatic mode active
  esp_going_home = esp_move && !esp_automode && plc_bit_go_home && !(x_home_reached && y_home_reached);
  esp_manual = esp_move && !esp_automode;                                       // Manual mode active
  esp_man_pen_dn = esp_manual && plc_bit_man_pen_dn;                            // Manual pen control
  esp_man_move_x_pos = esp_manual && plc_bit_man_move_x_pos;                    // Manual X+
  esp_man_move_x_neg = esp_manual && plc_bit_man_move_x_neg;                    // Manual X-
  esp_man_move_y_pos = esp_manual && plc_bit_man_move_y_pos;                    // Manual Y+
  esp_man_move_y_neg = esp_manual && plc_bit_man_move_y_neg;                    // Manual Y-
  esp_home = x_home_reached && y_home_reached;                                  // Both axes homed
  esp_target_move = esp_manual && plc_bit_move_to_target;                       // Target move active
  esp_target_pen_dn = esp_target_move && plc_bit_target_pen_dn;                 // Target move pen control
}

uint32_t numexpected = 1;
uint32_t autoPaintCurrPoint, autoPaintLastContDone;
uint16_t activeContourNum = 0;                                                  // Contour number of current automatic point
uint16_t activePointFlags = 0;                                                  // Flags of current automatic point

void writePointToBuffer()                                                       // Write one point to buffer
{

  if (pointsInBuffer >= bufferSize) return;                                     // Store one point in circular buffer

  if (plccmd.speed > 0)                                                         // Ignore zero-speed points
  {

    buffer[writeIndex].contournum = plccmd.contournum;
    buffer[writeIndex].pointnum = plccmd.pointnum;
    buffer[writeIndex].speed_mm_min = plccmd.speed;
    buffer[writeIndex].coord_x = plccmd.coord_x;
    buffer[writeIndex].coord_y = plccmd.coord_y;
    buffer[writeIndex].pointflags = plccmd.pointflags;

    writeIndex++;                                                               // Advance write pointer
    if (writeIndex >= bufferSize) writeIndex = 0;
    pointsInBuffer ++;                                                          // Update occupancy
    numexpected++;                                                              // Count accepted points
  }
}

void penUp()                                                                    // Raise pen
{
  uint32_t duty = (penUpPulse_micsec * 65535) / 20000;                          // Convert pulse width to PWM duty // Pulse * resoution * micsec of 50 hz
  ledcWrite(PULSE_PEN_PIN, duty);                                               // Apply servo position
  Serial.print("PenUp");
  esp_penDn = false;                                                            // Update pen state
}

void penDn()                                                                    // Lower pen
{
  uint32_t duty = (penDnPulse_micsec * 65535) / 20000;                          // Convert pulse width to PWM duty
  ledcWrite(PULSE_PEN_PIN, duty);                                               // Apply servo position
  Serial.print("PenDn");
  esp_penDn = true;                                                             // Update pen state
}

uint32_t penChangeStart = 0;                                                    // Pen movement start time

void startPenMove(bool penDown)                                                 // Start pen movement
{
  if (penDown)
    penDn();
  else
    penUp();

  penChanging = true;                                                           // Mark pen transition active
  penChangeStart = millis();                                                    // Store transition start time
}

uint16_t start_x, start_y, target_x, target_y, target_speed_steps_sec;          // Current and target motion parameters
int32_t steps_x, steps_y;                                                       // Required steps per axis
bool dir_x_positive, dir_y_positive, target_pen_dn;                             // Target direction and pen state

void setMotorEnable(bool enable)                                                // Enable or disable stepper drivers
{
  if (enable)
    digitalWrite(MOV_EN_PIN, LOW);                                              // Enable drivers (active low)
  else
    digitalWrite(MOV_EN_PIN, HIGH);                                             // Disable drivers
}

void setDirPin(bool positive, int pin)                                          // Set motor direction output
{
  if (positive)
    digitalWrite(pin, LOW);                                                     // Positive direction
  else
    digitalWrite(pin, HIGH);                                                    // Negative direction
}

void setTransientError(uint16_t errorCode)
{
  transient_error_code = errorCode;
  transient_error_start = millis();
}

uint16_t getActiveError()                                                       // Get current highest priority error
{
  bool transient_active = millis() - transient_error_start < TRANSIENT_ERROR_TIME_MS;

  if (transient_active && transient_error_code >= 3000) return transient_error_code;          // Transient HIGH error
  if (esp_estop) return ERR_ESTOP_ACTIVE;
  if (tripped) return 4000;
  if (blocked) return 4001;
  if (x_limit_reached) return ERR_X_LIMIT_REACHED;                                            // X positive limit reached
  if (y_limit_reached) return ERR_Y_LIMIT_REACHED;                                            // Y positive limit reached
  if (transient_active && transient_error_code != ERR_NONE) return transient_error_code;      // Transient LOW error

  transient_error_code = ERR_NONE;                                                            // Clear expired transient error
  return ERR_NONE;                                                                            // No active error
}

void clearDrawingState()                                                        // Reset drawing and motion state
{

  Serial.println("!!! clearDrawingState CALLED");

  portENTER_CRITICAL(&timerMux);                                                // Protect timer-shared variables

  one_move_permit = false;                                                      // Block current move
  autoMoveDone = false;                                                         // Clear pending automatic completion
  targetMoveDone = false;                                                       // Clear pending target completion

  pointsInBuffer = 0;                                                           // Clear buffered points
  writeIndex = 0;
  readIndex = 0;

  steps_x = 0;
  steps_y = 0;
  steps_done_main = 0;
  steps_done_not_main = 0;
  steps_main_total = 0;
  steps_not_main_total = 0;

  digitalWrite(PULSE_X_PIN, LOW);
  digitalWrite(PULSE_Y_PIN, LOW);
  stepPulseHigh_X = false;
  stepPulseHigh_Y = false;
  micsec_gone = 0;                                                              // Reset motion timer counter
  bres_debt = 0;                                                                // Reset Bresenham error accumulator

  portEXIT_CRITICAL(&timerMux);

  numexpected = 1;
  autoPaintCurrPoint = 0;
  autoPaintLastContDone = 0;
  activeContourNum = 0;                                                         // Clear active contour data
  activePointFlags = 0;                                                         // Clear active point flags
  drw_finished = false;
  drawingActive = false;
  target_pen_dn = false;
  targetMovePending = false;                                                    // Clear pending target movement request
  move_interrupted = false;                                                     // Clear interrupted move state

  setMotorEnable(false);                                                        // Disable stepper drivers
  penUp();                                                                      // Move pen to safe position
}

void consumeAutoPoint()
{
    readIndex++;
    if (readIndex >= bufferSize) readIndex = 0;

    portENTER_CRITICAL(&timerMux);
    if (pointsInBuffer > 0) pointsInBuffer--;
    portEXIT_CRITICAL(&timerMux);
}

void autoPaintingCmd()                                                          // Prepare next automatic move
{

  int32_t target_x_steps, start_x_steps, target_y_steps, start_y_steps;

  start_x = (step_coord_x * 100) / steps_per_mm;                                // Current X position in 0.01 mm
  start_y = (step_coord_y * 100) / steps_per_mm;                                // Current Y position in 0.01 mm

  target_x = buffer[readIndex].coord_x;                                         // Load target X coordinate
  target_y = buffer[readIndex].coord_y;                                         // Load target Y coordinate

  target_speed_steps_sec = buffer[readIndex].speed_mm_min * steps_per_mm / 60;  // Convert mm/min to steps/s
  target_pen_dn = ((buffer[readIndex].pointflags >> 1) & 1);                    // Decode target pen state

  if (target_pen_dn != esp_penDn)                                               // Change pen state before motion
  {
    startPenMove(target_pen_dn);
    return;
  }

  autoPaintCurrPoint = buffer[readIndex].pointnum;                              // Update current point number
  activeContourNum = buffer[readIndex].contournum;                              // Store contour of current point
  activePointFlags = buffer[readIndex].pointflags;                              // Store flags until movement is completed
  drawingActive = true;

  responsetoplc.drawingState = 1;                                               // RUNNING

  target_x_steps = (target_x * steps_per_mm + 50) / 100;                        // Convert target X to steps
  start_x_steps = step_coord_x;                          // Convert current X to steps
  steps_x = target_x_steps - start_x_steps;                                     // Count of steps needed by X (with sign)

  target_y_steps = (target_y * steps_per_mm + 50) / 100;
  start_y_steps = step_coord_y;
  steps_y = target_y_steps - start_y_steps;

  if (steps_x == 0 && steps_y == 0)
  {

      portENTER_CRITICAL(&timerMux);
      autoMoveDone = true;
      portEXIT_CRITICAL(&timerMux);

      return;
  }

  dir_x_positive = dir_y_positive = false;                                      // Reset direction flags
  axis_x_main = false;                                                          // Default Y as main axis
  if (steps_x >= 0) dir_x_positive = true;                                      // Select X direction
  if (steps_y >= 0) dir_y_positive = true;                                      // Select Y direction
  if (abs(steps_x) >= abs(steps_y)) axis_x_main = true;                         // Select longest axis as main

  if (axis_x_main)
  {
    dist_made = abs(steps_x);                                                   // Bresenham main-axis distance
    dist_debt = abs(steps_y);                                                   // Bresenham secondary-axis distance
  }
  else
  {
    dist_made = abs(steps_y);                                                   // Bresenham main-axis distance
    dist_debt = abs(steps_x);                                                   // Bresenham secondary-axis distance
  }

  if (target_speed_steps_sec == 0) return;                                      // Reject invalid speed
  int32_t new_step_period = TIMER_FREQ / target_speed_steps_sec;                // Step needed every ... micsec

  portENTER_CRITICAL(&timerMux);
  steps_main_total = (axis_x_main ? abs(steps_x) : abs(steps_y));               // Count of steps needed by main axis (no sign)
  steps_not_main_total = (axis_x_main ? abs(steps_y) : abs(steps_x));           // Count of steps needed by other axis (no sign)
  steps_done_main = 0;
  steps_done_not_main = 0;
  stepPulseHigh_X = 0;
  stepPulseHigh_Y = 0;

  bres_debt = 0;
  micsec_gone = 0;
  step_period_micsec = new_step_period;

  setMotorEnable(esp_move);                                                     // Enable motors if motion is allowed
  setDirPin(dir_x_positive, DIR_X_PIN);                                         // Apply X direction
  setDirPin(dir_y_positive, DIR_Y_PIN);                                         // Apply Y direction
  dirSettleTicks = 1;                                                           // 1 tic = 10 micsec
  one_move_permit = true;                                                       // Start move execution
  portEXIT_CRITICAL(&timerMux);

}

bool man_x_active, man_y_active;                                                // Manual axis activity flags

void manualMove()                                                               // Execute manual movement
{
  target_speed_steps_sec =  plccmd.man_move_speed * steps_per_mm / 60;          // Set manual movement speed

  if (target_speed_steps_sec == 0)
  {
    portENTER_CRITICAL(&timerMux);
    one_move_permit = false;
    portEXIT_CRITICAL(&timerMux);

    setMotorEnable(false);
    return;
  }

  if (esp_man_pen_dn && !esp_penDn)                                             // Lower pen on request
  {
    penDn();
  }

  if (!esp_man_pen_dn && esp_penDn)                                             // Raise pen on request
  {
    penUp();
  }

  man_x_active = esp_man_move_x_pos or esp_man_move_x_neg;                      // Check X-axis jog command
  man_y_active = esp_man_move_y_pos or esp_man_move_y_neg;                      // Check Y-axis jog command

  dir_x_positive = esp_man_move_x_pos;                                          // Select X direction
  dir_y_positive = esp_man_move_y_pos;                                          // Select Y direction
  rtrig_manual.update(esp_manual && !esp_automode && !esp_going_home);          // Detect manual mode activation
  rtrig_dir_change.update(esp_man_move_x_pos, esp_man_move_x_neg, esp_man_move_y_pos, esp_man_move_y_neg);

  if (rtrig_dir_change.dir == 0)                                                // No active jog direction
  {
    portENTER_CRITICAL(&timerMux);
    one_move_permit = false;
    stepPulseHigh_X = false;
    stepPulseHigh_Y = false;
    digitalWrite(PULSE_X_PIN, LOW);
    digitalWrite(PULSE_Y_PIN, LOW);
    portEXIT_CRITICAL(&timerMux);

    setMotorEnable(false);
    return;
  }

  setMotorEnable(esp_move);                                                     // Enable motors if motion is allowed
  setDirPin(dir_x_positive, DIR_X_PIN);                                         // Apply X direction
  setDirPin(dir_y_positive, DIR_Y_PIN);                                         // Apply Y direction

  if (rtrig_manual.Q || rtrig_dir_change.Q)                                     // Initialize new manual move
  {
    portENTER_CRITICAL(&timerMux);
    one_move_permit = true;
    step_period_micsec = TIMER_FREQ / target_speed_steps_sec;                   // Step needed every ... micsec
    micsec_gone = 0;
    stepPulseHigh_X = 0;
    stepPulseHigh_Y = 0;
    portEXIT_CRITICAL(&timerMux);
  }
}

void targetMove()                                                               // Execute target movement
{
  int32_t target_x_steps, start_x_steps, target_y_steps, start_y_steps;

  target_speed_steps_sec =  plccmd.target_move_speed * steps_per_mm / 60;       // Set target movement speed

  start_x = (step_coord_x * 100) / steps_per_mm;                                // Current X position in 0.01 mm
  start_y = (step_coord_y * 100) / steps_per_mm;                                // Current Y position in 0.01 mm

  target_x = plccmd.target_x;                                                   // Load target X coordinate
  target_y = plccmd.target_y;                                                   // Load target Y coordinate

  target_pen_dn = esp_target_pen_dn;

  if (target_pen_dn != esp_penDn)
  {
      startPenMove(target_pen_dn);
      return;
  }

  target_x_steps = (target_x * steps_per_mm + 50) / 100;                        // Convert target X to steps
  start_x_steps = step_coord_x;                          // Convert current X to steps
  steps_x = target_x_steps - start_x_steps;                                     // Count of steps needed by X (with sign)

  target_y_steps = (target_y * steps_per_mm + 50) / 100;
  start_y_steps = step_coord_y;
  steps_y = target_y_steps - start_y_steps;

  if (steps_x == 0 && steps_y == 0)                                             // Target position already reached
  {
    targetMoveDone = true;
    return;
  }

  dir_x_positive = dir_y_positive = false;                                      // Reset direction flags
  axis_x_main = false;                                                          // Default Y as main axis
  if (steps_x >= 0) dir_x_positive = true;                                      // Select X direction
  if (steps_y >= 0) dir_y_positive = true;                                      // Select Y direction
  if (abs(steps_x) >= abs(steps_y)) axis_x_main = true;                         // Select longest axis as main

  if (axis_x_main)
  {
    dist_made = abs(steps_x);                                                   // Bresenham main-axis distance
    dist_debt = abs(steps_y);                                                   // Bresenham secondary-axis distance
  }
  else
  {
    dist_made = abs(steps_y);                                                   // Bresenham main-axis distance
    dist_debt = abs(steps_x);                                                   // Bresenham secondary-axis distance
  }

  if (target_speed_steps_sec == 0) return;                                      // Reject invalid speed

  int32_t new_step_period = TIMER_FREQ / target_speed_steps_sec;                // Step needed every ... micsec

  portENTER_CRITICAL(&timerMux);
  steps_main_total = (axis_x_main ? abs(steps_x) : abs(steps_y));               // Count of steps needed by main axis (no sign)
  steps_not_main_total = (axis_x_main ? abs(steps_y) : abs(steps_x));           // Count of steps needed by other axis (no sign)
  steps_done_main = 0;
  steps_done_not_main = 0;
  stepPulseHigh_X = 0;
  stepPulseHigh_Y = 0;

  bres_debt = 0;
  micsec_gone = 0;
  step_period_micsec = new_step_period;

  setMotorEnable(esp_move);                                                     // Enable motors if motion is allowed
  setDirPin(dir_x_positive, DIR_X_PIN);                                         // Apply X direction
  setDirPin(dir_y_positive, DIR_Y_PIN);                                         // Apply Y direction
  dirSettleTicks = 1;                                                           // 1 tic = 10 micsec
  one_move_permit = true;                                                       // Start move execution
  portEXIT_CRITICAL(&timerMux);
}

void goHome()                                                                   // Start homing movement
{
  setMotorEnable(esp_move);                                                     // Enable motors if motion is allowed
  setDirPin(false, DIR_X_PIN);                                                  // Move X toward home
  setDirPin(false, DIR_Y_PIN);                                                  // Move Y toward home

  target_speed_steps_sec =  plccmd.man_move_speed * steps_per_mm / 60;          // Set homing speed
  target_pen_dn = false;                                                        // Keep pen raised
  dir_x_positive = dir_y_positive = false;                                      // Set negative movement direction

  portENTER_CRITICAL(&timerMux);
  one_move_permit = true;
  step_period_micsec = TIMER_FREQ / target_speed_steps_sec;                     // Step needed every ... micsec
  micsec_gone = 0;
  stepPulseHigh_X = 0;
  stepPulseHigh_Y = 0;
  portEXIT_CRITICAL(&timerMux);
}

void buildResponse()                                                            // Build plc response
{
  zsw_rdyForNextPnt = (pointsInBuffer < bufferSize);                            // Buffer has free space
  zsw_rdyForEnabled = !esp_stop && !esp_estop;                                  // Motion enable conditions met
  zsw_enabled = digitalRead(MOV_EN_PIN) == LOW;                                 // Motor drivers enabled
  zsw_off1 = esp_stop or !zsw_enabled;                                          // Controlled stop active
  zsw_off2 = esp_estop;                                                         // Emergency stop active
  zsw_penDn = esp_penDn;                                                        // Current pen state
  zsw_rdyContinueDrw = !zsw_enabled && (readIndex > 0 or (readIndex == 0 && (steps_x != 0 or steps_y != 0)));
  zsw_rdyStartNewDrw = !zsw_enabled && !one_move_permit && readIndex == 0;
  zsw_actDrwingProcc = drawingActive;

  responsetoplc.zsw = 0;
  if (zsw_rdyForNextPnt) responsetoplc.zsw |= (1 << 0);                         // Bit0: Ready for next point
  if (zsw_rdyForEnabled) responsetoplc.zsw |= (1 << 1);                         // Bit1: Ready to enable
  if (zsw_enabled) responsetoplc.zsw |= (1 << 2);                               // Bit2: Motor drivers enabled
  if (esp_stop) responsetoplc.zsw |= (1 << 3);                                  // Bit3: Stop active
  if (esp_estop) responsetoplc.zsw |= (1 << 4);                                 // Bit4: Emergency stop active
  if (esp_penDn) responsetoplc.zsw |= (1 << 5);                                 // Bit5: Pen down
  if (zsw_rdyContinueDrw) responsetoplc.zsw |= (1 << 6);                        // Bit6: Ready to continue drawing
  if (zsw_rdyStartNewDrw) responsetoplc.zsw |= (1 << 7);                        // Bit7: Ready for new drawing
  if (zsw_actDrwingProcc) responsetoplc.zsw |= (1 << 8);                        // Bit8: Drawing active
  if (x_home_reached) responsetoplc.zsw |= (1 << 9);                            // Bit9: X home reached
  if (y_home_reached) responsetoplc.zsw |= (1 << 10);                           // Bit10: Y home reached
  if (x_limit_reached) responsetoplc.zsw |= (1 << 11);                          // Bit11: X limit reached
  if (y_limit_reached) responsetoplc.zsw |= (1 << 12);                          // Bit12: Y limit reached
  if (esp_automode) responsetoplc.zsw |= (1 << 13);                             // Bit13: Automatic mode active
  if (esp_going_home) responsetoplc.zsw |= (1 << 14);                           // Bit14: Homing active
  if (esp_manual) responsetoplc.zsw |= (1 << 15);                               // Bit15: Manual mode active

  responsetoplc.numexpected = numexpected;                                      // Expected point number
  responsetoplc.lastcontdone = autoPaintLastContDone;                           // Last completed contour
  responsetoplc.currpoint = autoPaintCurrPoint;                                 // Current point number
  portENTER_CRITICAL(&timerMux);
  responsetoplc.coord_x = (step_coord_x * 100 + 40) / steps_per_mm;                  // Current X in 0.01 mm
  responsetoplc.coord_y = (step_coord_y * 100 + 40) / steps_per_mm;
  bool busy = one_move_permit || stepPulseHigh_X || stepPulseHigh_Y || targetMovePending || penChanging;
  responsetoplc.motion = (accepted ? 1 : 0) | (complete && !busy ? 2 : 0) |
                         (busy ? 4 : 8) | (tripped ? 16 : 0) | (referenced ? 32 : 0) |
                         (blocked ? 64 : 0);
  portEXIT_CRITICAL(&timerMux);
  responsetoplc.sequence = sequenceSeen;
  responsetoplc.targetId = accepted ? acceptedId : 0;
  responsetoplc.magic = 0x3656;
  responsetoplc.pointsInBuffer = pointsInBuffer;                                // Current buffer occupancy
  responsetoplc.errorCode = getActiveError();                                   // No active error // Not used so far
  responsetoplc.lastconrcvd = plccmd.contournum;
}

void haltMotion(bool latch)
{
  portENTER_CRITICAL(&timerMux);
  if (latch) tripped = true;
  if (tripped || stepPulseHigh_X || stepPulseHigh_Y) referenced = false;
  one_move_permit = false;
  stepPulseHigh_X = false;
  stepPulseHigh_Y = false;
  targetMovePending = false;
  targetMoveDone = false;
  autoMoveDone = false;
  autoHomeRequested = false;
  accepted = complete = false;
  digitalWrite(PULSE_X_PIN, LOW);
  digitalWrite(PULSE_Y_PIN, LOW);
  setMotorEnable(false);
  portEXIT_CRITICAL(&timerMux);
  rtrig_target.update(false);
  rtrig_homing.update(false);
  rtrig_manual.update(false);
  rtrig_dir_change.update(false, false, false, false);
  if (esp_penDn) startPenMove(false);
}

void linkFault(const char *reason)
{
  haltMotion(true);
  esp_move = esp_automode = esp_target_move = esp_going_home = false;
  haveSequence = false;
  client.setConnectionTimeout(20);  // Bound the FIN wait when the PLC has lost power
  client.stop();
  Serial.print("TCP disconnected: ");
  Serial.println(reason);
}

void reportListener(bool listening)
{
  Serial.print(listening ? "TCP LISTEN " : "TCP NO LISTEN ");
  Serial.print(TCP_PORT);
  if (Ethernet.hardwareStatus() == EthernetW5500) {
    Serial.print(" Sn_SR hex:");
    for (uint8_t i = 0; i < MAX_SOCK_NUM; ++i) {
      EthernetClient socket(i);  // Read-only handle, does not allocate a socket
      Serial.print(" ");
      Serial.print(socket.status(), HEX);
    }
  }
  Serial.println();
}

void serviceTcp()
{
  static bool linkDown = false, listening = false;
  static uint32_t lastPollUs = 0;
  const uint32_t now = micros();

  // A half-open socket may remain ESTABLISHED forever. A partial frame is not activity.
  if (client) {
    if (client.status() != W5500_ESTABLISHED) linkFault("peer closed");
    else if (uint32_t(now - (haveSequence ? lastGoodUs : tcpAcceptedUs)) >= LINK_US)
      linkFault(haveSequence ? "frame timeout" : "first frame timeout");
  }

  if ((client || linkDown) && uint32_t(now - lastPollUs) < 20000) return;
  lastPollUs = now;
  const bool down = Ethernet.linkStatus() == LinkOFF;
  if (down != linkDown) {
    linkDown = down;
    Serial.println(down ? "Ethernet link down" : "Ethernet link up");
    listening = false;
  }
  if (down) {
    if (client) linkFault("link down");
    return;
  }

  // Ethernet 2.0.2 accepts once, even without data, and replenishes LISTEN.
  // Continue servicing the server while one PLC owns the connection.
  EthernetClient incoming = server.accept();
  if (incoming) {
    if (client || incoming.status() != W5500_ESTABLISHED) {
      incoming.setConnectionTimeout(1);
      incoming.stop();
      Serial.println("TCP extra or closing socket released");
    } else {
      client = incoming;
      tcpAcceptedUs = micros();
      haveSequence = false;
      haltMotion(true);
      Serial.print("TCP connected socket ");
      Serial.println(client.getSocketNumber());
    }
  }
  const bool ready = bool(server);
  if (ready != listening) {
    listening = ready;
    reportListener(ready);
  }
}

void sendResponse()
{
  responsetoplc.crc = crc16(&responsetoplc, SEND_SIZE-2);
  if (client.write(reinterpret_cast<uint8_t *>(&responsetoplc), SEND_SIZE) != SEND_SIZE) linkFault("send failed");
}

#pragma endregion

#pragma region OB35

hw_timer_t *timer = NULL;                                                       // Hardware timer handle

void IRAM_ATTR motionTick()                                                     // Motion timer interrupt
{

  // Independent of blocking Ethernet calls. Stop both outputs even if loop() stalls.
  bool expired = !tripped && uint32_t(micros()-lastGoodUs) >= LINK_US;
  if (expired) tripped = true;
  if (expired || (tripped && (one_move_permit || stepPulseHigh_X || stepPulseHigh_Y))) {
    digitalWrite(PULSE_X_PIN, LOW);
    digitalWrite(PULSE_Y_PIN, LOW);
    digitalWrite(MOV_EN_PIN, HIGH);
    one_move_permit = false;
    stepPulseHigh_X = false;
    stepPulseHigh_Y = false;
    return;
  }
  if (tripped || !one_move_permit) return;                                                 // No active move

  bool pulseWasHigh = false;

  if (stepPulseHigh_X)
  {
      digitalWrite(PULSE_X_PIN, LOW);
      stepPulseHigh_X = false;

      dir_x_positive ? (step_coord_x += 1) : (step_coord_x -= 1);

      axis_x_main
          ? steps_done_main = steps_done_main + 1
          : steps_done_not_main = steps_done_not_main + 1;

      pulseWasHigh = true;
  }

  if (stepPulseHigh_Y)
  {
      digitalWrite(PULSE_Y_PIN, LOW);
      stepPulseHigh_Y = false;

      dir_y_positive ? (step_coord_y += 1) : (step_coord_y -= 1);

      axis_x_main
          ? steps_done_not_main = steps_done_not_main + 1
          : steps_done_main = steps_done_main + 1;

      pulseWasHigh = true;
  }

  if (pulseWasHigh)
      return;

  if (esp_estop || esp_stop || !esp_move)                                       // Block motion on stop
  {
    return;
  }

  if (esp_going_home || autoHomeRequested)                                      // Execute homing movement
  {
    micsec_gone += 10;                                                          // Accumulate timer ticks

    if (x_home_reached && y_home_reached)                                       // Both axes homed
    {
      one_move_permit = false;
      esp_going_home = false;
      setMotorEnable(false);
      return;
    }

    if (micsec_gone >= step_period_micsec)                                      // Generate next homing step
    {
      micsec_gone -= step_period_micsec;

      if (!x_home_reached)
      {
        digitalWrite(PULSE_X_PIN, HIGH);
        stepPulseHigh_X = true;
      }

      if (!y_home_reached)
      {
        digitalWrite(PULSE_Y_PIN, HIGH);
        stepPulseHigh_Y = true;
      }
    }

    return;
  }

  if (esp_manual && !esp_target_move)                                           // Execute manual jog
  {
    micsec_gone += 10;                                                          // Accumulate timer ticks

    if (micsec_gone >= step_period_micsec)                                      // Generate next manual step
    {
      micsec_gone -= step_period_micsec;

      if (man_x_active && ((!x_home_reached && esp_man_move_x_neg) or (!x_limit_reached && esp_man_move_x_pos)))
      {
        digitalWrite(PULSE_X_PIN, HIGH);
        stepPulseHigh_X = true;
      }

      if (man_y_active && ((!y_home_reached && esp_man_move_y_neg) or (!y_limit_reached && esp_man_move_y_pos)))
      {
        digitalWrite(PULSE_Y_PIN, HIGH);
        stepPulseHigh_Y = true;
      }
    }
    return;
  }

  if (dirSettleTicks > 0)                                                       // Wait after direction change
  {
    dirSettleTicks = dirSettleTicks - 1;
    return;
  }

  bool xMotionBlocked = (steps_x != 0) && ((dir_x_positive && x_limit_reached) || (!dir_x_positive && x_home_reached)); // Block X motion toward active limit
  bool yMotionBlocked = (steps_y != 0) && ((dir_y_positive && y_limit_reached) || (!dir_y_positive && y_home_reached)); // Block Y motion toward active limit

  if ((esp_automode || esp_target_move) && (xMotionBlocked || yMotionBlocked ||
      (esp_target_move && (fixedCommand.stw & 0x2000) && (x_limit_reached || y_limit_reached))))
  {
    blocked = true;
    one_move_permit = false;                                                     // Stop current coordinated move
    setMotorEnable(false);                                                       // Disable motor drivers
    return;
  }

  if (esp_automode or esp_target_move)                                          // Execute automatic move
  {
    micsec_gone += 10;                                                          // Accumulate timer ticks

    if (micsec_gone >= step_period_micsec)                                      // Generate next main-axis step
    {
      micsec_gone -= step_period_micsec;

      if (axis_x_main)
      {
        digitalWrite(PULSE_X_PIN, HIGH);
        stepPulseHigh_X = true;
        bres_debt += dist_debt;                                                 // Add dist Y not made by step

        if (bres_debt >= dist_made)                                             // Time to make step by Y
        {
          digitalWrite(PULSE_Y_PIN, HIGH);
          stepPulseHigh_Y = true;
          bres_debt -= dist_made;
        }
      }
      else
      {
        digitalWrite(PULSE_Y_PIN, HIGH);
        stepPulseHigh_Y = true;
        bres_debt += dist_debt;                                                 // Add dist X not made by step

        if (bres_debt >= dist_made)                                             // Time to make step by X
        {
          digitalWrite(PULSE_X_PIN, HIGH);
          stepPulseHigh_X = true;
          bres_debt -= dist_made;
        }
      }
    }

    if (steps_done_main >= steps_main_total && steps_done_not_main >= steps_not_main_total)
    {
      one_move_permit = false;

      if (esp_automode) autoMoveDone = true;                                     // Automatic drawing point completed
      if (esp_target_move) targetMoveDone = true;                                // Target movement completed
    }

    return;
  }
}

#pragma endregion

#pragma region OB100

void IRAM_ATTR ob35_timer()
{
  portENTER_CRITICAL_ISR(&timerMux);
  motionTick();
  portEXIT_CRITICAL_ISR(&timerMux);
}

void setup()                                                                    // Initialize hardware and communication
{

  timer = timerBegin(TIMER_FREQ);                                               // Timer created with 1MHz freq
  timerAttachInterrupt(timer, &ob35_timer);                                     // Call ob35 when timer alarm occurs
  timerAlarm(timer, 10, true, 0);                                               // Alarm every 10 micsec, cyclically, infinity reps

  pinMode(MOV_EN_PIN, OUTPUT);                                                  // Motor enable output
  pinMode(PULSE_X_PIN, OUTPUT);                                                 // X-axis step output
  pinMode(PULSE_Y_PIN, OUTPUT);                                                 // Y-axis step output
  pinMode(DIR_X_PIN, OUTPUT);                                                   // X-axis direction output
  pinMode(DIR_Y_PIN, OUTPUT);                                                   // Y-axis direction output

  digitalWrite(MOV_EN_PIN, HIGH);                                               // Disable motor drivers
  digitalWrite(PULSE_X_PIN, LOW);                                               // Reset X step output
  digitalWrite(PULSE_Y_PIN, LOW);                                               // Reset Y step output
  digitalWrite(DIR_X_PIN, LOW);                                                 // Set default X direction
  digitalWrite(DIR_Y_PIN, LOW);                                                 // Set default Y direction

  pinMode(X_HOME_PIN, INPUT_PULLUP);                                            // X home switch input
  pinMode(Y_HOME_PIN, INPUT_PULLUP);                                            // Y home switch input
  pinMode(X_LIMIT_PIN, INPUT_PULLUP);                                           // X limit switch input
  pinMode(Y_LIMIT_PIN, INPUT_PULLUP);                                           // Y limit switch input

  ledcAttach(PULSE_PEN_PIN, 50, 16);                                            // SG90s, 50Hz, PWM resolution

  penUp();
  Serial.begin(115200);                                                         // Start serial diagnostics

  Serial.println("ESP32 + W5500 start");

  SPI.begin(PIN_W5500_SCK, PIN_W5500_MISO, PIN_W5500_MOSI, PIN_W5500_CS);       // Initialize W5500 SPI bus
  Ethernet.init(PIN_W5500_CS);                                                  // Set Ethernet chip-select pin

  Ethernet.begin(mac, espIp);                                                   // Start Ethernet with static IP

  Serial.print("Local IP: ");
  Serial.println(Ethernet.localIP());

  server.begin();                                                               // Start TCP server
  Serial.print("ScanV6 TCP recovery / hardware ");
  Serial.println(Ethernet.hardwareStatus());
  if (!server) reportListener(false);
}

#pragma endregion

#pragma region OB1

void loop()                                                                     // Main control cycle
{
  x_home_reached = readStableInput(X_HOME_PIN) == HIGH;                         // Read X home switch
  y_home_reached = readStableInput(Y_HOME_PIN) == HIGH;                         // Read Y home switch
  x_limit_reached = readStableInput(X_LIMIT_PIN) == HIGH;                       // Read X limit switch
  y_limit_reached = readStableInput(Y_LIMIT_PIN) == HIGH;                       // Read Y limit switch

  if (!esp_target_move && !esp_automode)
  {
      portENTER_CRITICAL(&timerMux);

      if (x_home_reached)
          step_coord_x = 0;

      if (y_home_reached)
          step_coord_y = 0;

      portEXIT_CRITICAL(&timerMux);
  }

  bool homed = x_home_reached && y_home_reached;
  if (homed && !tripped && !esp_target_move && !esp_automode && !one_move_permit)
    referenced = true;

  rtrig_homed.update(homed);
  if (rtrig_homed.Q && (esp_going_home || autoHomeRequested))
  {
      clearDrawingState();                                                      // Reset drawing, buffer and motion state
      responsetoplc.drawingState = 0;                                           // IDLE - ready for new drawing
  }

  if (autoMoveDone)                                                             // Process completed automatic move
  {
    portENTER_CRITICAL(&timerMux);
    autoMoveDone = false;                                                       // Reset automatic completion flag
    portEXIT_CRITICAL(&timerMux);

    if ((activePointFlags >> 0) & 1)
    {
        autoPaintLastContDone = activeContourNum;
    }

    if ((activePointFlags >> 2) & 1)                                            // Drawing finished state
    {
        drw_finished = true;
        drawingActive = false;                                                  // Drawing finished after final point is reached
        responsetoplc.drawingState = 3;                                         // Drawing completed
      }

    consumeAutoPoint();
    move_interrupted = false;                                                   // Interrupted automatic move completed successfully
  }

  if (targetMoveDone)
  {
    portENTER_CRITICAL(&timerMux);
    targetMoveDone = false;
    complete = accepted && !tripped && !blocked;
    portEXIT_CRITICAL(&timerMux);
    move_interrupted = false;
  }

  if (tripped && (esp_move || accepted || referenced || autoHomeRequested)) haltMotion(true);
  serviceTcp();

  if (client && client.available() >= RCV_SIZE) {
    if (!readCommand()) { linkFault("invalid frame or sequence"); return; }
    {
      bool auto_move_active = esp_automode && one_move_permit;
      bool wasTarget = esp_target_move;
      bool wasHome = esp_going_home;
      bool wasAuto = esp_automode;
      bool scan = plccmd.stw & 0x2000;
      bool neutralStop = !(plccmd.stw & 1) && (plccmd.stw & 2) && !(plccmd.stw & 0x3fd4);
      portENTER_CRITICAL(&timerMux);
      uint32_t now = micros();
      if (uint32_t(now-lastGoodUs) >= LINK_US) tripped = true;
      lastGoodUs = now;
      if (tripped) referenced = false;
      if (neutralStop) { tripped = false; blocked = false; }
      decodeContrWord();
      bool targetChanged = accepted && (plccmd.targetId != acceptedId ||
        plccmd.target_x != fixedCommand.target_x || plccmd.target_y != fixedCommand.target_y ||
        plccmd.target_move_speed != fixedCommand.target_move_speed || ((plccmd.stw ^ fixedCommand.stw) & 0x3000));
      bool invalid = esp_target_move && (!plccmd.targetId || !plccmd.target_move_speed ||
        (plccmd.stw & 0x0790) || targetChanged || (scan && (!referenced || x_limit_reached ||
        y_limit_reached || esp_target_pen_dn || plccmd.target_x > 26265 || plccmd.target_y > 27435 ||
        plccmd.target_move_speed > 3000)));
      if (invalid || esp_estop) tripped = true;
      bool cancel = tripped || !esp_move || (wasTarget && !esp_target_move) ||
                    (wasHome && !esp_going_home) || (wasAuto && !esp_automode && !autoHomeRequested);
      if (cancel) one_move_permit = false;
      portEXIT_CRITICAL(&timerMux);
      if (cancel) haltMotion(tripped);
      if (tripped) {
        esp_move = esp_target_move = esp_manual = esp_automode = esp_going_home = false;
        if (penChanging && millis()-penChangeStart >= PEN_MOVE_TIME_MS) penChanging = false;
        buildResponse();
        sendResponse();
        return;
      }
      rtrig_stop.update(esp_stop);
      rtrig_estop.update(esp_estop);
      rtrig_target.update(esp_target_move);

      if (rtrig_target.Q) {
        bool running = responsetoplc.drawingState == 1;
        clearDrawingState();
        if (running) responsetoplc.drawingState = 2;
        fixedCommand = plccmd;
        acceptedId = plccmd.targetId;
        accepted = targetMovePending = true;
        complete = false;
      }

      if ((rtrig_stop.Q || rtrig_estop.Q) && auto_move_active)                     // Stop/Estop during auto = PAUSE, not reset
      {
        move_interrupted = true;
        stopped_x = step_coord_x;
        stopped_y = step_coord_y;                                                  // Remember interrupted AUTO/TARGET move
        setTransientError(ERR_MOTION_INTERRUPTED);                                 // Report interruption for 500 ms
        setMotorEnable(false);                                                     // Disable stepper drivers
      }

      rtrig_clean.update(esp_clean);                                               // Detect CLEAN command activation

      if (rtrig_clean.Q)
      {
        clearDrawingState();                                                       // Clear current drawing and motion state
        responsetoplc.drawingState = 0;                                            // IDLE - ready for new drawing
        setTransientError(ERR_BUFFER_CLEANED);                                     // Report manual buffer cleanup for 500 ms
      }

      if (penChanging)                                                             // Monitor pen transition delay
      {
        if (millis() - penChangeStart >= PEN_MOVE_TIME_MS)
        {
          penChanging = false;                                                     // Pen movement complete
        }
      }

      rtrig_homing.update(esp_going_home || autoHomeRequested);                    // CHANGED: also fires on our own auto-home request

      if (rtrig_homing.Q)
      {
          if (responsetoplc.drawingState == 1)
          {
              clearDrawingState();                                                                  // Discard drawing before homing
              responsetoplc.drawingState = 2;
          }

          startPenMove(false);                                                                      // Raise pen before homing
      }

      if (esp_move && (esp_going_home || autoHomeRequested) && plccmd.man_move_speed && !penChanging && !one_move_permit) goHome();      // Homing mode

      if (autoHomeRequested && x_home_reached && y_home_reached)
      {
          autoHomeRequested = false;                                                                // Clear once actually homed
          responsetoplc.drawingState = 0;                                                           // IDLE - homing completed
      }

      bool manualJogActive = esp_man_move_x_pos || esp_man_move_x_neg || esp_man_move_y_pos || esp_man_move_y_neg;
      rtrig_manual_jog.update(manualJogActive);

      if (rtrig_manual_jog.Q && responsetoplc.drawingState == 1)
      {
          clearDrawingState();
          responsetoplc.drawingState = 2;
      }

      bool manualEntryActive = esp_manual && !esp_automode && !esp_going_home && !esp_target_move && !autoHomeRequested;

      if (manualEntryActive) manualMove();

      if (targetMovePending && esp_target_move && !esp_going_home && !penChanging && !one_move_permit)
      {
        targetMove();
        if (!penChanging && (one_move_permit || targetMoveDone)) targetMovePending = false;         // Request accepted or target already reached
      }

      if (move_interrupted && (step_coord_x != stopped_x || step_coord_y != stopped_y))             // Reset drawing data
      {
          responsetoplc.drawingState = 2;                                                           // Drawing aborted
          clearDrawingState();
      }

      if (numexpected == plccmd.pointnum && pointsInBuffer < bufferSize) writePointToBuffer();      // Accept next sequential point
      if (esp_estop || tripped) setMotorEnable(false);                                                         // If estop activated

      buildResponse();                                                                              // Prepare PLC status frame
      sendResponse();                                                                               // Send PLC status frame

      if (drw_finished && esp_move && !tripped && esp_automode) autoHomeRequested = true;
    }
  }

  if (!tripped && !blocked && !penChanging && !one_move_permit && !autoMoveDone && esp_automode && esp_move && pointsInBuffer > 0) autoPaintingCmd();    // Start next buffered move

}

#pragma endregion
