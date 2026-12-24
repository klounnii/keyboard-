// Языковая модель: вероятность слова после одного и двух предыдущих.
// train_lm словарь.klx out.grams минПар минТроек предел_МБ вес:файл...   (g++ -O2 -fopenmp)
// Формат KLM1 (всё little-endian, читается с диска без загрузки в память):
//   u32 magic, words, pairs, contexts, triples; u32 смещения шести разделов
//   pairOff u32[words+2]; pairLam u8[words+1]; pairs u32[] (слово<<8 | -40·log10 p), внутри строки по возрастанию слова;
//   ctxOff u32[words+2] по ближнему слову; ctx u32[] (дальнее слово<<8 | λ), triOff u32[contexts+1]; triples u32[]
// Слово номер words означает начало фразы.
#include <bits/stdc++.h>
#include <parallel/algorithm>
using namespace std; typedef uint64_t U; typedef uint32_t u;
static vector<string> W; static unordered_map<string,int> ID; static map<string,long> OOV;
static void lexicon(const char*p){ ifstream f(p,ios::binary); string d((istreambuf_iterator<char>(f)),{}); auto g=[&](size_t i){u x;memcpy(&x,&d[i],4);return x;}; u n=g(4),o=g(16),b=g(20);
 const char*al="абвгдежзийклмнопрстуфхцчшщъыьэюя"; for(u i=0;i<n;i++){ u a=g(o+4*i),e=g(o+4*i+4); string w; for(u k=a;k<e;k++){int c=(unsigned char)d[b+k]-1; if(c==32)w+='-'; else w.append(al+2*c,2);} ID[w]=i; W.push_back(w);} }
struct Tok{ int S,N=-1; int a,b; string w; vector<U>*bi,*tri; bool latin=false; bool oov=false;
 void word(){ if(w.empty()){ if(latin){a=b=N;latin=false;} return; } string x=w; w.clear(); bool l=latin; latin=false; while(!x.empty()&&x.back()=='-')x.pop_back(); size_t p=0; while(p<x.size()&&x[p]=='-')p++; x.erase(0,p); if(x.empty()){a=b=N;return;}
  auto it=l?ID.end():ID.find(x); if(it==ID.end()){ if(oov&&!l)OOV[x]++; a=b=N; return; }
  int c=it->second; if(b!=N){ bi->push_back((U)b<<20|c); if(a!=N)tri->push_back((U)b<<40|(U)a<<20|c);} a=b;b=c; }
 void brk(){ word(); a=N;b=S; }
 void line(const string&s){ a=N;b=S;w.clear();latin=false; size_t i=0,n=s.size(); while(i<n){ unsigned char c=s[i]; if(c<128){ if(isalnum(c)||c=='_'||c=='@'||c=='/')latin=true; else if(c=='-'){ if(!w.empty()&&!latin)w+='-'; else if(i+1<n&&s[i+1]==' '){word();a=b=N;} } else if(c=='.'||c=='!'||c=='?'||c==';'||c==':')brk(); else word(); i++; continue; }
   if((c==0xD0||c==0xD1)&&i+1<n){ unsigned v=(c&31)<<6|(s[i+1]&63); if(v==0x401||v==0x451)v=0x435; if(v>=0x410&&v<=0x42F)v+=32; if(v>=0x430&&v<=0x44F){ w+=(char)(0xC0|v>>6); w+=(char)(0x80|(v&63)); } else latin=true; i+=2; continue; }
   int len=c>=0xF0?4:c>=0xE0?3:2; string t=s.substr(i,len); if(t=="—"||t=="–"){word();a=b=N;} else if(t=="…")brk(); else word(); i+=len; } word(); } };
struct E{U k;float c;};
static vector<E> rle(vector<U>&v,float w){ __gnu_parallel::sort(v.begin(),v.end()); vector<E> r; for(size_t i=0;i<v.size();){ size_t j=i; while(j<v.size()&&v[j]==v[i])j++; r.push_back({v[i],(j-i)*w}); i=j; } vector<U>().swap(v); return r; }
static vector<E> add(const vector<E>&a,const vector<E>&b){ vector<E> r; r.reserve(a.size()+b.size()); size_t i=0,j=0; while(i<a.size()||j<b.size()){ if(j==b.size()||(i<a.size()&&a[i].k<b[j].k))r.push_back(a[i++]); else if(i==a.size()||b[j].k<a[i].k)r.push_back(b[j++]); else {r.push_back({a[i].k,a[i].c+b[j].c});i++;j++;} } return r; }
int main(int c,char**v){ lexicon(v[1]); u n=W.size(); cerr<<"слов "<<n<<"\n"; float minB=atof(v[3]),minT=atof(v[4]); double limit=atof(v[5])*1e6; vector<E> B,T; bool wantOOV=getenv("OOV");
 for(int i=6;i<c;i++){ string s=v[i]; size_t p=s.find(':'); float w=stof(s.substr(0,p)); vector<U> bi,tri; ifstream f(s.substr(p+1)); string l; Tok t; t.S=n; t.bi=&bi; t.tri=&tri; t.oov=wantOOV; while(getline(f,l))t.line(l); cerr<<s<<" слов "<<bi.size()/1e6<<" млн\n"; B=add(B,rle(bi,w)); T=add(T,rle(tri,w)); }
 if(wantOOV){ vector<pair<long,string>> o; for(auto&x:OOV)o.push_back({x.second,x.first}); sort(o.rbegin(),o.rend()); for(size_t i=0;i<o.size()&&i<6000;i++)printf("%ld %s\n",o[i].first,o[i].second.c_str()); }
 auto q=[](double p){return (u)min(255.0,max(0.0,round(-log10(max(p,1e-9))*40)));}; auto lam=[](double x){return (u)min(255.0,max(1.0,round(x*255)));};
 vector<u> po(n+2),pv,co(n+2),cv,to{0},tv; vector<unsigned char> pl(n+1,255); const double D=0.7; size_t i=0;
 for(u b=0;b<=n;b++){ po[b]=pv.size(); size_t j=i; double tot=0; while(j<B.size()&&(B[j].k>>20)==b){tot+=B[j].c;j++;} double kept=0; if(tot>=3)for(size_t k=i;k<j;k++)if(B[k].c>=minB){double p=(B[k].c-D)/(tot+1);kept+=p;pv.push_back((u)(B[k].k&0xFFFFF)<<8|q(p));} pl[b]=lam(1-kept); i=j; } po[n+1]=pv.size();
 // тройки: оставляем те, где они заметно меняют вероятность; если не влезли в предел, поднимаем порог
 size_t fixed=24+(n+2)*8+(n+4)+pv.size()*4;
 for(float m=minT;;m+=0.5){ cv.clear();to.assign(1,0);tv.clear(); i=0; for(u b=0;b<=n;b++){ co[b]=cv.size(); while(i<T.size()&&(T[i].k>>40)==b){ U h=T[i].k>>20; size_t j=i; double tot=0; while(j<T.size()&&(T[j].k>>20)==h){tot+=T[j].c;j++;} double kept=0; size_t was=tv.size(); if(tot>=3)for(size_t k=i;k<j;k++)if(T[k].c>=m){double p=(T[k].c-D)/(tot+1);kept+=p;tv.push_back((u)(T[k].k&0xFFFFF)<<8|q(p));} if(tv.size()>was){cv.push_back((u)(h&0xFFFFF)<<8|lam(1-kept));to.push_back(tv.size());} i=j; } } co[n+1]=cv.size();
  double size=fixed+cv.size()*8+4+tv.size()*4; cerr<<"порог "<<m<<": пар "<<pv.size()<<", контекстов "<<cv.size()<<", троек "<<tv.size()<<", МБ "<<size/1e6<<"\n"; if(size<=limit)break; }
 while(pl.size()%4)pl.push_back(0); u h[11]={0x314D4C4B,n,(u)pv.size(),(u)cv.size(),(u)tv.size()}; u at=44; size_t sz[6]={po.size()*4,pl.size(),pv.size()*4,co.size()*4,cv.size()*4,to.size()*4}; for(int k=0;k<6;k++){h[5+k]=at;at+=sz[k];}
 ofstream o(v[2],ios::binary); o.write((char*)h,44); o.write((char*)po.data(),sz[0]);o.write((char*)pl.data(),sz[1]);o.write((char*)pv.data(),sz[2]);o.write((char*)co.data(),sz[3]);o.write((char*)cv.data(),sz[4]);o.write((char*)to.data(),sz[5]);o.write((char*)tv.data(),tv.size()*4); }
