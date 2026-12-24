// Обучает модель запятых для клавиатуры: логистическая регрессия на хешированных признаках промежутка между словами.
// С -DTSYA -DBITS_=18 тем же способом учит выбирать «тся» или «ться» (Resources/tsya.bin).
// g++ -O3 -march=native -pthread; train_commas words.txt out.bin passes shard...   (d:файл означает реплики диалогов: берём все, качество меряем на них)
// words.txt: «слово категория» (1 сказуемое, 2 инфинитив). Признаки повторены в Core/Sources/KlavaCore/Commas.swift.
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <cmath>
#include <string>
#include <vector>
#include <unordered_map>
#include <thread>
#include <fstream>
#include <algorithm>
#include <random>
using namespace std; typedef uint32_t u32;
#ifndef BITS_
#define BITS_ 20
#endif
const u32 BITS = BITS_, N = 1u << BITS;
unordered_map<u32, uint8_t> cat;
struct W { u32 h, s; uint8_t c; };           // хеш слова, хеш окончания, категория
struct G { W w; uint8_t brk; uint8_t end = 0; u32 base = 0; };   // brk перед словом: 0 пробел, 1 запятая, 2 граница; end: 1 «тся», 2 «ться», если бывает и то и другое
static u32 fnv(const u32* p, int n) { u32 h = 2166136261u; for (int i = 0; i < n; i++) h = (h ^ p[i]) * 16777619u; return h; }
static inline u32 mix(u32 t, u32 a, u32 b = 0, u32 c = 0) { u32 h = t * 0x9E3779B1u; for (u32 x : {a, b, c}) { h ^= x; h *= 0x85EBCA6Bu; h ^= h >> 15; } h *= 0xC2B2AE35u; h ^= h >> 16; return h & (N - 1); }
static vector<float> wt[2], g2[2];

static void tokenize(const string& s, vector<G>& out) {
  out.clear(); int brk = 2; size_t i = 0, n = s.size(); u32 buf[64]; int k = 0; bool other = false;
  auto flush = [&] { if (!k && !other) return; G g; if (other) { g.w = {1, 1, 0}; } else { while (k && buf[k-1] == '-') k--; if (!k) return; u32 h = fnv(buf, k); auto it = cat.find(h); int t = min(k, 3); g.w = {h, fnv(buf + k - t, t), it == cat.end() ? (uint8_t)0 : it->second}; } 
#ifdef TSYA
    if (!other && k > 5 && buf[k-1] == 0x44F && buf[k-2] == 0x441) { int soft = buf[k-3] == 0x44C, m = k - 2 - soft; if (buf[m-1] == 0x442) {
      u32 v[64]; memcpy(v, buf, m * 4); v[m] = 0x441; v[m+1] = 0x44F; u32 a = fnv(v, m + 2); v[m] = 0x44C; v[m+1] = 0x441; v[m+2] = 0x44F; u32 b = fnv(v, m + 3); auto x = cat.find(a), y = cat.find(b);
      if (x != cat.end() && y != cat.end() && x->second == 1 && y->second == 2) { g.end = 1 + soft; g.base = a; } } }
#endif
    g.brk = brk; out.push_back(g); brk = 0; k = 0; other = false; };
  while (i < n) {
    unsigned char c = s[i]; u32 u; if (c < 0x80) { u = c; i++; } else if (c < 0xE0) { u = (c & 31) << 6 | (s[i+1] & 63); i += 2; } else if (c < 0xF0) { u = (c & 15) << 12 | (s[i+1] & 63) << 6 | (s[i+2] & 63); i += 3; } else { u = 0xFFFF; i += 4; }
    if (u >= 0x410 && u <= 0x42F) u += 32; if (u == 0x401 || u == 0x451) u = 0x435;
    if (u >= 0x430 && u <= 0x44F) { if (k < 63) buf[k++] = u; }
    else if (u == '-' && k) { if (k < 63) buf[k++] = '-'; }
    else if ((u >= 'a' && u <= 'z') || (u >= 'A' && u <= 'Z') || (u >= '0' && u <= '9')) other = true;
    else { flush(); if (u == ' ' || u == 0xA0) {} else if (u == ',') brk = max(brk, 1); else brk = 2; }
  }
  flush();
}
// признаки промежутка перед словом i; look: известно ли следующее слово
static int feats(const vector<G>& t, int i, bool look, u32* f) {
  static const W none = {0, 0, 0}; int a = i - 1; W r = t[i].w, l1 = t[a].w, l2 = none, l3 = none; u32 b2 = 2, b3 = 2;
  if (t[a].brk != 2 && a > 0) { l2 = t[a-1].w; b2 = t[a].brk; if (t[a-1].brk != 2 && a > 1) { l3 = t[a-2].w; b3 = t[a-1].brk; } }
  int st = a, v = t[a].w.c == 1, inf = t[a].w.c == 2; while (t[st].brk == 0 && st > 0 && i - st < 24) { st--; v += t[st].w.c == 1; inf += t[st].w.c == 2; }
  u32 V = min(v, 2) * 3 + min(inf, 2), S = t[st].w.h, B = t[st].brk, d = min(i - st, 9), C = l1.c * 3 + r.c; int k = 0;
  auto add = [&](u32 x) { f[k++] = x; };
  add(mix(1, 0)); add(mix(2, r.h)); add(mix(3, l1.h)); add(mix(4, l1.h, r.h)); add(mix(5, l2.h, l1.h, b2)); add(mix(6, l2.h, l1.h, r.h)); add(mix(7, l2.h, r.h, b2)); add(mix(8, l1.s, r.s)); add(mix(9, l1.s, r.h)); add(mix(10, l1.h, r.s));
  add(mix(11, V, r.h, B)); add(mix(12, V, C, B * 16 + d)); add(mix(13, S, r.h)); add(mix(14, S, V, B * 16 + r.c)); add(mix(15, S, d, r.c)); add(mix(16, d, r.h)); add(mix(17, l2.s, l1.s, r.s)); add(mix(18, l3.h, l2.h * 31 + l1.h, b3)); add(mix(19, V, r.s, l1.s)); add(mix(20, V, l1.h, r.c));
  if (look) { bool e = i + 1 >= (int)t.size() || t[i+1].brk == 2; W n = e ? none : t[i+1].w; add(mix(21, r.h, n.h)); add(mix(22, l1.h, r.h, n.h)); add(mix(23, V * 4 + n.c, r.h, B)); add(mix(24, l1.s, r.s, n.s)); add(mix(25, V, C * 3 + n.c, l1.s)); add(mix(26, l1.h, n.h)); add(mix(27, r.s, n.s, V)); add(mix(28, l1.s, r.h, n.s)); }
  return k;
}
static const char* informal[] = {" я ", " ты ", " мне ", " тебя ", " тебе ", " меня ", "ривет", "пасибо", "авай", " думаю", " знаю", " хочу", " завтра", " сегодня", "Я ", "Ты "};
static int weight(const string& s) { int c = 0; for (auto p : informal) c += s.find(p) != string::npos; return c >= 2 ? 3 : c; }
static bool good(const string& s, bool talk) {
  if (talk) { if (s.size() < 10 || s.find("http") != string::npos) return false; } else if (s.size() < 24 || s.size() > 1200) return false; char e = s.back(); if (!talk && !strchr(".!?", e)) return false; if (s.find("http") != string::npos || s.find("::") != string::npos || s.find('&') != string::npos) return false;
  int cy = 0, la = 0, cm = 0, wd = 1; for (unsigned char c : s) { if (c == 0xD0 || c == 0xD1) cy++; else if (isalnum(c)) la++; else if (c == ',') cm++; else if (c == ' ') wd++; } return cy > la * 8 && cm * 4 <= wd;
}
static u32 lineHash(const string& s) { u32 h = 7; for (unsigned char c : s) h = (h ^ c) * 16777619u; return h ^ h >> 13; }
struct Ev { float p; bool y; };
int main(int ac, char** av) {
  { ifstream f(av[1]); string w; int c; while (f >> w >> c) { vector<u32> b; for (size_t i = 0; i < w.size();) { unsigned char x = w[i]; if (x < 0x80) { b.push_back(x); i++; } else { b.push_back((x & 31) << 6 | (w[i+1] & 63)); i += 2; } } cat[fnv(b.data(), b.size())] = c; } }
  for (int m = 0; m < 2; m++) { wt[m].assign(N, 0); g2[m].assign(N, 1e-3f); }
  int passes = atoi(av[3]); vector<string> shards(av + 4, av + ac); vector<vector<Ev>> ev[2]; ev[0].resize(shards.size()); ev[1].resize(shards.size());
  for (int p = 0; p <= passes; p++) { vector<thread> th; for (size_t q = 0; q < shards.size(); q++) th.emplace_back([&, q, p] {
      bool talk = shards[q].rfind("d:", 0) == 0; ifstream f(talk ? shards[q].substr(2) : shards[q]); string s; vector<G> t; u32 x[40]; long n = 0;
      while (getline(f, s)) { while (!s.empty() && isspace((unsigned char)s.back())) s.pop_back(); if (!good(s, talk)) continue; int w = talk ? 2 : weight(s); u32 h = lineHash(s); bool held = h % 60 == 0; if (held != (p == passes)) continue; if (!held && w == 0 && h % 3) continue; if (held && !talk) continue;
        tokenize(s, t); n++; float lr = 0.12f * (w == 0 ? 0.6f : w == 1 ? 1.f : 1.6f) / (1 + p);
        for (int i = 1; i < (int)t.size(); i++) { if (t[i].brk == 2 || t[i].w.h == 1 || t[i-1].w.h == 1) continue; bool y = t[i].brk == 1;
#ifdef TSYA   // та же модель, другой вопрос: «тся» или «ться»; само слово показываем без окончания
          if (!t[i].end) continue; y = t[i].end == 2; W keep = t[i].w; const u32 tail[3] = {0x442, 0x441, 0x44F}; t[i].w = {t[i].base, fnv(tail, 3), t[i].brk};
#endif
          for (int m = 0; m < 2; m++) { int k = feats(t, i, m, x); float z = 0; for (int j = 0; j < k; j++) z += wt[m][x[j]]; float pr = 1 / (1 + expf(-z)); if (held) { ev[m][q].push_back({z, y}); continue; }
            float g = pr - y; if (fabsf(g) < 1e-3f) continue; for (int j = 0; j < k; j++) { float& G2 = g2[m][x[j]]; G2 += g * g; wt[m][x[j]] -= lr * g / sqrtf(G2); } }
#ifdef TSYA
          t[i].w = keep;
#endif
        } }
      fprintf(stderr, "pass %d shard %zu lines %ld\n", p, q, n); }); for (auto& a : th) a.join(); }
  FILE* o = fopen(av[2], "wb"); u32 hd[4] = {0x314D4F43u /*COM1*/, BITS, 0, 0}; float mx = 6.35f; float sc = mx / 127; memcpy(&hd[2], &sc, 4); fwrite(hd, 4, 4, o);
  for (int m = 0; m < 2; m++) { vector<int8_t> q(N); for (u32 i = 0; i < N; i++) q[i] = (int8_t)lrintf(max(-127.f, min(127.f, wt[m][i] / sc))); fwrite(q.data(), 1, N, o); } fclose(o);
  for (int m = 0; m < 2; m++) { vector<Ev> e; for (auto& v : ev[m]) e.insert(e.end(), v.begin(), v.end()); long pos = 0; for (auto& a : e) pos += a.y; printf("model %d: gaps %zu commas %ld\n", m, e.size(), pos);
    for (float th : {-1.f, 0.f, .5f, 1.f, 1.5f, 2.f, 2.5f, 3.f, 4.f}) { long tp = 0, fp = 0; for (auto& a : e) if (a.p > th) (a.y ? tp : fp)++; printf("  z>%.1f recall %.1f%% precision %.1f%%\n", th, 100. * tp / pos, 100. * tp / max(1L, tp + fp)); } }
}
