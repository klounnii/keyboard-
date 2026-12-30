// Учит модель «фраза → эмодзи»: среднее векторов слов и один слой поверх. Работает на телефоне за доли миллисекунды.
// g++ -O3 -march=native -ffast-math -pthread train_emoji.cpp -o train_emoji
// train_emoji <train.txt из emoji_phrases.py> <labels.txt> <emoji.bin> [размер вектора] [слов] [проходов]
// Файл: "KEM1", числа u32: слов N, размер D, эмодзи L, длина подписей; хеши слов u32 по порядку; масштаб строк f32; векторы i8 N×D; веса f32 L×D; сдвиги f32 L; подписи через \n.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <random>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>
using namespace std;
static uint32_t fnv(const string& s) { uint32_t h = 2166136261u; for (unsigned char c : s) { h ^= c; h *= 16777619u; } return h; }
int main(int c, char** a) {
    int D = c > 4 ? atoi(a[4]) : 48, cap = c > 5 ? atoi(a[5]) : 40000, epochs = c > 6 ? atoi(a[6]) : 5;
    vector<string> names; { ifstream f(a[2]); string l; while (getline(f, l)) names.push_back(l); } int L = names.size();
    ifstream f(a[1]); string line; unordered_map<string, int> cnt; vector<string> lines;
    while (getline(f, line)) { size_t p = line.find(' '); while (p != string::npos) { size_t q = line.find(' ', p + 1); cnt[line.substr(p + 1, q == string::npos ? q : q - p - 1)]++; p = q; } lines.push_back(line); }
    vector<pair<int, string>> top; for (auto& x : cnt) if (x.second >= 15) top.push_back({x.second, x.first}); sort(top.rbegin(), top.rend()); if ((int)top.size() > cap) top.resize(cap);
    int N = top.size(); unordered_map<string, int> id; for (int i = 0; i < N; i++) id[top[i].second] = i;
    vector<int> tok, at{0}, y; for (auto& l : lines) { size_t p = l.find(' '); int lab = atoi(l.c_str() + 9), was = tok.size(); while (p != string::npos) { size_t q = l.find(' ', p + 1); auto it = id.find(l.substr(p + 1, q == string::npos ? q : q - p - 1)); if (it != id.end()) tok.push_back(it->second); p = q; } if ((int)tok.size() > was) { y.push_back(lab); at.push_back(tok.size()); } }
    lines.clear(); int M = y.size(); cerr << "фраз " << M << " слов " << N << " эмодзи " << L << "\n";
    vector<float> E((size_t)N * D), W((size_t)L * D), B(L); mt19937 g(1); uniform_real_distribution<float> u(-1.f / D, 1.f / D); for (auto& x : E) x = u(g);
    const int T = 4; vector<long> done(T); double total = (double)M * epochs;
    auto run = [&](int t) {
        mt19937 r(t + 7); vector<float> x(D), d(D), p(L); double loss = 0; long n = 0, all = (long)(total / T); float lr = 0;
        for (long k = 0; k < all; k++) {
            if (k % 1000 == 0) lr = 0.4f * (1 - (double)k / all);
            int i = r() % M, s = at[i], e = at[i + 1]; fill(x.begin(), x.end(), 0.f); int m = 0;
            for (int j = s; j < e; j++) { if (r() % 10 == 0) continue; const float* v = &E[(size_t)tok[j] * D]; for (int q = 0; q < D; q++) x[q] += v[q]; m++; } if (!m) continue; for (auto& q : x) q /= m;
            float mx = -1e9; for (int l = 0; l < L; l++) { const float* w = &W[(size_t)l * D]; float z = B[l]; for (int q = 0; q < D; q++) z += w[q] * x[q]; p[l] = z; mx = max(mx, z); }
            float z = 0; for (auto& q : p) { q = exp(q - mx); z += q; } fill(d.begin(), d.end(), 0.f);
            for (int l = 0; l < L; l++) { float gr = (l == y[i]) - p[l] / z; if (fabs(gr) < 1e-5f) continue; float* w = &W[(size_t)l * D]; float al = lr * gr; for (int q = 0; q < D; q++) { d[q] += al * w[q]; w[q] += al * x[q]; } B[l] += al * 0.1f; }
            loss -= log(p[y[i]] / z + 1e-9); n++; for (int j = s; j < e; j++) { float* v = &E[(size_t)tok[j] * D]; for (int q = 0; q < D; q++) v[q] += d[q] / m; }
            if (t == 0 && k % (all / 6 + 1) == 0 && n > 100) { fprintf(stderr, "%3.0f%% ошибка %.3f\n", 100.0 * k / all, loss / n); loss = n = 0; }
        }
    };
    vector<thread> th; for (int t = 0; t < T; t++) th.emplace_back(run, t); for (auto& t : th) t.join();
    vector<pair<uint32_t, int>> h; for (int i = 0; i < N; i++) h.push_back({fnv(top[i].second), i}); sort(h.begin(), h.end());
    ofstream o(a[3], ios::binary); auto u32 = [&](uint32_t v) { o.write((char*)&v, 4); }; string s; for (auto& n : names) s += (s.empty() ? "" : "\n") + n;
    o.write("KEM1", 4); u32(N); u32(D); u32(L); u32(s.size()); for (auto& x : h) u32(x.first); vector<int8_t> q((size_t)N * D);
    for (int k = 0; k < N; k++) { const float* v = &E[(size_t)h[k].second * D]; float m = 1e-9; for (int j = 0; j < D; j++) m = max(m, fabs(v[j])); float sc = m / 127; o.write((char*)&sc, 4); for (int j = 0; j < D; j++) q[(size_t)k * D + j] = (int8_t)lround(v[j] / sc); }
    o.write((char*)q.data(), q.size()); while (((size_t)o.tellp()) % 4) o.put(0); o.write((char*)W.data(), W.size() * 4); o.write((char*)B.data(), L * 4); o << s; cerr << "байт " << o.tellp() << "\n";
}
