/*
  Maze escape (Arduino port of maze_escape.py)

  - The maze is a rectangle. The car starts at a random cell near its
    center and does not know exactly where that is.
  - The car only knows how far it has moved from its start, per axis.
  - It stops once it is STOP_X cells left/right or STOP_Y cells up/down
    from its start. Those distances are just past the farthest a maze
    wall could be, so the only way to reach them is through the exit.
  - One random exit on the outer wall (different every run) opens into a
    straight path leading out past the stopping distance.
  - The solver explores one path at a time (DFS with backtracking).

  output goes to the Serial Monitor (115200 baud):
  the car's moves as it drives, then an ASCII picture of the maze and the
  final path. Send any character in the Serial Monitor for a new maze.

*/

#include <Arduino.h>

// ---------------- config ----------------
const int MAZE_COLS = 24;
const int MAZE_ROWS = 14;
const int START_JITTER = 2;        // start is within +/- this of the maze center

// Fixed, known stopping distances (cells from the start, per axis).
const int STOP_X = MAZE_COLS / 2 + START_JITTER + 1;
const int STOP_Y = MAZE_ROWS / 2 + START_JITTER + 1;

// Empty space around the maze so the exit path has room to reach STOP_X/Y.
const int PAD  = 2 * START_JITTER + 2;
const int COLS = MAZE_COLS + 2 * PAD;
const int ROWS = MAZE_ROWS + 2 * PAD;

const int GRID_CELLS = COLS * ROWS;
const int MAX_STACK  = MAZE_COLS * MAZE_ROWS + PAD + 2;   // longest possible path

// ---------------- directions ----------------
enum : uint8_t { DIR_N = 0, DIR_S = 1, DIR_E = 2, DIR_W = 3 };
const int8_t  DX[4]       = { 0, 0, 1, -1 };
const int8_t  DY[4]       = { -1, 1, 0, 0 };
const uint8_t OPP[4]      = { DIR_S, DIR_N, DIR_W, DIR_E };
const char    DIR_CHAR[4] = { 'N', 'S', 'E', 'W' };

// ---------------- state ----------------
uint8_t  walls[MAZE_COLS * MAZE_ROWS];   // bit d set = wall on side d (maze cells only)
uint8_t  marks[(GRID_CELLS + 7) / 8];    // visited / on-path bits over the whole grid
uint16_t stack[MAX_STACK];               // grid indices; for the solver, the car's path
int      sp = 0;

int     startX, startY;
int     exitX, exitY;                    // maze cell with the opening
uint8_t exitDir;                         // which side of it is open

// ---------------- grid helpers ----------------
bool inGrid(int x, int y) { return x >= 0 && x < COLS && y >= 0 && y < ROWS; }

bool inMaze(int x, int y) {
  return x >= PAD && x < PAD + MAZE_COLS && y >= PAD && y < PAD + MAZE_ROWS;
}

int  mazeIdx(int x, int y) { return (y - PAD) * MAZE_COLS + (x - PAD); }
uint16_t gridIdx(int x, int y) { return (uint16_t)(y * COLS + x); }
int  idxX(uint16_t i) { return i % COLS; }
int  idxY(uint16_t i) { return i / COLS; }

void clearMarks()          { memset(marks, 0, sizeof(marks)); }
void setMark(uint16_t i)   { marks[i >> 3] |= (1 << (i & 7)); }
bool getMark(uint16_t i)   { return marks[i >> 3] & (1 << (i & 7)); }

void push(uint16_t i) { if (sp < MAX_STACK) stack[sp++] = i; }

// Is (x, y) on the straight exit path outside the maze?
bool onCorridor(int x, int y) {
  if (!inGrid(x, y) || inMaze(x, y)) return false;
  int dx = x - exitX, dy = y - exitY;
  if (DX[exitDir] != 0) return dy == 0 && dx * DX[exitDir] > 0;
  return dx == 0 && dy * DY[exitDir] > 0;
}

// Can the car drive from (x, y) one cell in direction d?
// On the real car this is what the sensors would answer.
bool canMove(int x, int y, uint8_t d) {
  int nx = x + DX[d], ny = y + DY[d];
  if (!inGrid(nx, ny)) return false;
  bool a = inMaze(x, y), b = inMaze(nx, ny);
  if (a && b)  return !(walls[mazeIdx(x, y)] & (1 << d));
  if (a && !b) return x == exitX && y == exitY && d == exitDir;
  if (!a && b) return nx == exitX && ny == exitY && d == OPP[exitDir];
  return onCorridor(x, y) && onCorridor(nx, ny);
}

// The only thing the car can measure: distance from its start, per axis.
bool reachedStop(int x, int y) {
  return abs(x - startX) >= STOP_X || abs(y - startY) >= STOP_Y;
}

// ---------------- generation ----------------
void openRandomExit() {
  // Every (maze cell, side) pair on the outer wall is a candidate.
  int count = 0;
  for (int y = PAD; y < PAD + MAZE_ROWS; y++)
    for (int x = PAD; x < PAD + MAZE_COLS; x++)
      for (uint8_t d = 0; d < 4; d++)
        if (!inMaze(x + DX[d], y + DY[d])) count++;

  int pick = random(count);
  for (int y = PAD; y < PAD + MAZE_ROWS; y++)
    for (int x = PAD; x < PAD + MAZE_COLS; x++)
      for (uint8_t d = 0; d < 4; d++)
        if (!inMaze(x + DX[d], y + DY[d]) && pick-- == 0) {
          exitX = x; exitY = y; exitDir = d;
          walls[mazeIdx(x, y)] &= ~(1 << d);
          return;
        }
}

void generateMaze() {
  memset(walls, 0x0F, sizeof(walls));   // every cell starts with all 4 walls
  clearMarks();
  sp = 0;
  push(gridIdx(startX, startY));
  setMark(gridIdx(startX, startY));

  while (sp > 0) {                      // randomized DFS, inside the rectangle only
    uint16_t c = stack[sp - 1];
    int x = idxX(c), y = idxY(c);
    uint8_t opts[4], n = 0;
    for (uint8_t d = 0; d < 4; d++) {
      int nx = x + DX[d], ny = y + DY[d];
      if (inMaze(nx, ny) && !getMark(gridIdx(nx, ny))) opts[n++] = d;
    }
    if (n == 0) { sp--; continue; }
    uint8_t d = opts[random(n)];
    int nx = x + DX[d], ny = y + DY[d];
    walls[mazeIdx(x, y)]   &= ~(1 << d);
    walls[mazeIdx(nx, ny)] &= ~(1 << OPP[d]);
    setMark(gridIdx(nx, ny));
    push(gridIdx(nx, ny));
  }
  openRandomExit();
}

// ---------------- solving ----------------
int movesPrinted = 0;

void printMove(char c) {
  Serial.print(c);
  if (++movesPrinted % 64 == 0) Serial.println();
}

// DFS, one path at a time. The stack is the car's current path.
// Prints every move: uppercase = exploring, lowercase = backing up.
bool solve() {
  clearMarks();
  sp = 0;
  movesPrinted = 0;
  push(gridIdx(startX, startY));
  setMark(gridIdx(startX, startY));

  while (sp > 0) {
    uint16_t c = stack[sp - 1];
    int x = idxX(c), y = idxY(c);
    if (reachedStop(x, y)) return true;          // far enough from start: escaped

    uint8_t opts[4], n = 0;
    for (uint8_t d = 0; d < 4; d++)
      if (canMove(x, y, d) && !getMark(gridIdx(x + DX[d], y + DY[d]))) opts[n++] = d;

    if (n > 0) {
      uint8_t d = opts[random(n)];               // or a fixed order, e.g. left-first
      uint16_t next = gridIdx(x + DX[d], y + DY[d]);
      setMark(next);
      push(next);
      printMove(DIR_CHAR[d]);
    } else {
      sp--;                                      // dead end: back up one cell
      if (sp > 0) {
        uint16_t prev = stack[sp - 1];
        for (uint8_t d = 0; d < 4; d++)
          if (gridIdx(x + DX[d], y + DY[d]) == prev) printMove(DIR_CHAR[d] + ('a' - 'A'));
      }
    }
  }
  return false;
}

// ---------------- drawing (ASCII) ----------------
bool visible(int x, int y) { return inGrid(x, y) && (inMaze(x, y) || onCorridor(x, y)); }

void printMaze() {
  // After solving, marks hold the final path.
  clearMarks();
  for (int i = 0; i < sp; i++) setMark(stack[i]);
  uint16_t endIdx = sp > 0 ? stack[sp - 1] : 0xFFFF;

  // only print the maze plus the side the exit path sticks out of
  int x0 = PAD, x1 = PAD + MAZE_COLS, y0 = PAD, y1 = PAD + MAZE_ROWS;
  if (exitDir == DIR_W) x0 = 0;
  if (exitDir == DIR_E) x1 = COLS;
  if (exitDir == DIR_N) y0 = 0;
  if (exitDir == DIR_S) y1 = ROWS;

  for (int y = y0; y <= y1; y++) {
    // line of horizontal walls above row y
    for (int x = x0; x <= x1; x++) {
      bool corner = visible(x - 1, y - 1) || visible(x, y - 1) ||
                    visible(x - 1, y)     || visible(x, y);
      Serial.print(corner ? '+' : ' ');
      if (x == x1) break;
      bool above = visible(x, y - 1), here = visible(x, y);
      bool wall = (above && here) ? !canMove(x, y - 1, DIR_S) : (above || here);
      Serial.print(wall ? F("--") : F("  "));
    }
    Serial.println();
    if (y == y1) break;

    // row of cells with vertical walls
    for (int x = x0; x <= x1; x++) {
      bool left = visible(x - 1, y), here = visible(x, y);
      bool wall = (left && here) ? !canMove(x - 1, y, DIR_E) : (left || here);
      Serial.print(wall ? '|' : ' ');
      if (x == x1) break;
      uint16_t i = gridIdx(x, y);
      if (x == startX && y == startY) Serial.print(F("S "));
      else if (i == endIdx)           Serial.print(F("C "));
      else if (getMark(i))            Serial.print(F(". "));
      else                            Serial.print(F("  "));
    }
    Serial.println();
  }
}

// ---------------- main ----------------
void runOnce() {
  startX = PAD + MAZE_COLS / 2 + random(-START_JITTER, START_JITTER + 1);
  startY = PAD + MAZE_ROWS / 2 + random(-START_JITTER, START_JITTER + 1);

  generateMaze();

  Serial.println();
  Serial.println(F("Car moves (uppercase = exploring, lowercase = backing up):"));
  bool escaped = solve();
  Serial.println();
  Serial.println();

  printMaze();

  Serial.print(escaped ? F("Escaped. Path length: ") : F("No way out. Path length: "));
  Serial.print(sp - 1);
  Serial.print(F(" cells, total moves: "));
  Serial.println(movesPrinted);
  Serial.println(F("S = start, C = car, . = final path. Send any key for a new maze."));
}

void setup() {
  Serial.begin(115200);
  randomSeed(analogRead(A0));    // leave A0 unconnected for a better seed
  runOnce();
}

void loop() {
  if (Serial.available()) {
    while (Serial.available()) Serial.read();
    runOnce();
  }
}
