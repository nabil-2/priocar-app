// CPU kernel for fleet.py. Independent red-to-green approaches, not a city
// traffic assignment. Each policy sees the SAME potential arrivals and errors.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <iostream>
#include <random>
#include <vector>

using namespace std;
constexpr double dt = .25;
constexpr double still = 2/3.6, moving = 4/3.6;
constexpr double absent = -999;
struct Forecast { double change, begin, end; };
struct Phase {
  int stream;
  long long onset;
  double red, green, received, greenReceived, east, north, length, turn, greenShare;
  Forecast base, adjusted;
};
struct RNG {
  mt19937_64 gen;
  double unit() { return (gen() >> 11) * 0x1.0p-53; }
  double u(double lo, double hi) { return lo + (hi-lo)*unit(); }
  double normal() { return sqrt(-2*log(1-unit()))*cos(6.28318530718*unit()); }
};
struct Driver {
  double desired, arrival, length, gap, reaction, headway, acceleration, brake;
  double accuracy, bias, lag, obey;
  uint64_t noise;
};
struct State {
  double x = 1e4, v = 0, release = absent, limit = 0, decision = absent;
  double stopped = absent, restarted = absent, stoppedAt = absent;
  double firstFix = absent, measurement = absent, near = absent;
  double speed = absent, distance = absent, wait = absent, stopWait = absent;
  double startX = absent, startT = absent, stoppedPrediction = absent;
  double steadyAt = absent, steadySpeed = absent;
  double fitsX = absent, fitsV = absent, fitsMargin = absent;
  bool active = false, responded = false, movingAtStart = false;
  vector<double> fixes;
};
struct Metrics {
  int crossed = 0, stopped = 0, responded = 0, settled = 0;
  double totalWait = 0;
  void write() const {
    cout << ' ' << crossed << ' ' << stopped << ' ' << responded << ' '
         << settled << ' ' << totalWait;
  }
};

// Independent of visit duration or which policy is being evaluated.
double jitter(uint64_t seed, int tick) {
  uint64_t z = seed + uint64_t(tick)*0x9e3779b97f4a7c15ULL;
  z = (z^(z>>30))*0xbf58476d1ce4e5b9ULL;
  z = (z^(z>>27))*0x94d049bb133111ebULL;
  return ((z^(z>>31)) >> 11)*0x1.0p-52 - 1;
}

// Mirror GreenWindow.band. The simulated driver may coast but never accelerate
// to catch a light or treat an average including a stop as a cruising target.
double advisory(const Forecast& f, double t, double x, double e, double kmh, int cap) {
  if (f.change <= t || f.end-t < 6 || f.begin-t > 60 || f.begin < 0 ||
      x < 50 || x > 250 || kmh < 15 || kmh > cap+1 || e > 18) return 0;
  double hi = min<double>(cap, floor(kmh));
  if (f.begin > t) hi = min(hi, floor((x-e-3)*3.6/(f.begin-t)));
  double lo = max({15., ceil(kmh*.65), ceil((x+e+3)*3.6/(f.end-t))});
  return lo <= hi ? (lo+hi)/7.2 : 0;
}

void gps(State& s, const Driver& c, const Phase& p, const Forecast& f,
         int cap, double t, int tick) {
  const double x = s.x + c.bias + c.accuracy*.23*jitter(c.noise, tick);
  if (x < .5 || x > 250 || c.accuracy > 18) return;
  const double v = max(0., s.v + .20*jitter(~c.noise, tick));
  if (s.startX < 0 && x >= 35 && c.accuracy <= 10 && t >= p.received+c.lag) {
    s.startX = x;
    s.startT = t;
  }
  if (s.startX > 0 && v >= moving) s.movingAtStart = true;
  const bool seesGreen = t >= p.greenReceived + c.lag && t-p.red < 65;
  if (seesGreen && x <= 12 && v >= moving && s.near < 0 && s.startX > 0 &&
      t-s.startT >= 3) s.near = t;
  if (v*3.6 < 12 || abs(v-s.steadySpeed)*3.6 > 2) {
    s.steadyAt = v*3.6 < 12 ? absent : t;
    s.steadySpeed = v;
  }
  if (s.steadyAt < 0 && v*3.6 >= 12) {
    s.steadyAt = t;
    s.steadySpeed = v;
  }
  if (t >= p.greenReceived+c.lag || t < p.received+c.lag || t >= 100) return;
  // Only past and currently delivered information may change a target.
  if (s.limit == 0 && c.obey > 0) {
    double advised = advisory(f, t, x, c.accuracy, v*3.6, cap);
    if (advised > 0 && advised < s.v-.25) {
      s.limit = s.v + c.obey*(advised-s.v);
      s.decision = t+c.reaction;
    }
  }
  if (c.accuracy > 12) return;
  if (v < still && c.accuracy <= 10) {
    if (s.firstFix < 0) s.firstFix = t;
    if (s.fixes.size() < 30) s.fixes.push_back(x);
    if (t-s.firstFix >= 2 && s.stopWait < 0 && f.change > t) {
      s.stoppedPrediction = x;
      s.stopWait = t;
    }
  } else if (v >= moving && s.fixes.size() < 5) {
    s.firstFix = absent;
    s.fixes.clear();
  }
  if (v*3.6 < 12 || v*3.6 > cap || x <= c.accuracy+3 ||
      s.steadyAt < 0 || t-s.steadyAt < 3 || f.change <= t ||
      f.begin < 0 || f.end <= f.begin) return;
  const double first = (x-c.accuracy-3)/v;
  const double last = (x+c.accuracy+3)/v;
  if (first < 1 || last > 60) return;
  if (s.wait < 0 && f.begin > t+last && f.change-t-x/v >= 1.5) {
    s.wait = f.change-t-x/v;
    s.speed = v;
    s.distance = x;
  }
  if (s.fitsX < 0 && t+first > f.begin && t+last < f.end) {
    s.fitsX = x;
    s.fitsV = v;
    s.fitsMargin = t+first-f.change;
  }
}

// A kinematic following constraint bounds speed by both the driver's
// braking distance and the leader's available stopping distance.
Metrics run(const Phase& p, const Forecast& f, const vector<Driver>& cars,
            int cap, State& sample, int sampled) {
  vector<State> states(cars.size());
  Metrics metrics;
  for (int tick=0; tick*dt < p.red+p.green; tick++) {
    double t = tick*dt;
    double lead = -1e4, leadSpeed = 0, leadLength = 0;
    for (size_t j=0; j<cars.size(); ++j) {
      auto& c = cars[j];
      auto& s = states[j];
      if (!s.active) {
        if ((c.arrival-t)*c.desired > p.length) break;
        s.active = true;
        s.v = c.desired;
        // Do not inject a free-flow arrival into the back of a queue.
        const double needed = max(0.,(s.v*s.v-leadSpeed*leadSpeed)/(2*c.brake)+c.headway*s.v);
        s.x = max((c.arrival-t)*s.v, lead+(leadLength+c.length)*.5+c.gap+needed);
      }
      const double oldX = s.x, oldV = s.v;
      if (tick%2 == 0 && s.x > 0) gps(s, c, p, f, cap, t, tick);
      const double gap = lead > -1e3 ? s.x-lead-(leadLength+c.length)*.5-c.gap : 1e4;
      const double line = s.x-.5*c.length-c.gap*.7;
      const bool following = gap < line || t >= p.red;
      if (s.release < 0 && (j == 0 ? t >= p.red : (leadSpeed > .5 && gap > .1))
          && t >= p.red && s.stopped >= 0)
        s.release = t + c.reaction;
      double desired = c.desired;
      if (s.limit > 0 && t >= s.decision && t < p.greenReceived+c.lag && s.v > still) {
        desired = min(desired, s.limit);
        s.responded = true;
      }
      if (s.stopped >= 0 && s.restarted < 0 &&
          (s.release < 0 || t < s.release)) desired = 0;
      const double available = max(0., following ? gap : line);
      const double headway = following ? c.headway : .16;
      const double front = following ? leadSpeed : 0;
      const double bh = c.brake*headway;
      const double safe = sqrt(front*front + bh*bh + 2*c.brake*available)-bh;
      const double preferred = clamp(desired, max(0., s.v-c.brake*dt), s.v+c.acceleration*dt);
      s.v = min(preferred, safe);
      double distance = min(available, .5*(s.v + oldV)*dt);
      s.x -= distance;
      if (s.x > 0 && s.v < still && s.stopped < 0) {
        s.stopped = t+dt;
        s.stoppedAt = s.x;
      }
      if (s.stopped >= 0 && s.restarted < 0 && s.v >= moving)
        s.restarted = t+dt;
      lead = oldX; leadSpeed = oldV; leadLength = c.length;
    }
  }
  sample = states[sampled];
  if (sample.movingAtStart && sample.fixes.size() >= 5) {
    auto& d = sample.fixes;
    sort(d.begin(), d.end());
    double mid = (d[(d.size()-1)/2]+d[d.size()/2])*.5;
    size_t stable = count_if(d.begin(), d.end(), [mid](double x){return abs(x-mid)<=5;});
    if (stable*4 >= d.size()*3 && sample.startX-mid >= max(4.,cars[sampled].accuracy))
      sample.measurement = mid;
  }
  for (auto& s : states) {
    metrics.crossed += s.x <= 0;
    metrics.responded += s.responded;
    if (s.stopped >= 0) {
      metrics.stopped++;
      if (s.restarted >= 0) {
        metrics.settled++;
        metrics.totalWait += s.restarted - s.stopped;
      }
    }
  }
  return metrics;
}

void episode(const Phase& p, int replica, uint64_t seed) {
  uint64_t streamSeed = seed ^ (uint64_t(p.stream)<<32) ^ uint64_t(replica);
  RNG profile{mt19937_64(streamSeed)};
  RNG rng{mt19937_64(streamSeed ^ uint64_t(p.onset))};
  // Sustained demand by approach and replica with a visit-specific perturbation.
  // Demand is hypothetical. Use the PRECEDING green share to vary loading
  // with the observed service opportunity, never the current future green.
  const double load = (replica%4==1 ? profile.u(.92,1.28) : profile.u(.25,.89));
  double hourly = clamp(1550*p.greenShare*load*rng.u(.68,1.32), 90., 1200.);
  int cap = profile.unit() < .32 ? 30 : 50;
  double speed = (cap - 4*p.turn)/3.6 * rng.u(.79,.98);
  vector<Driver> cars;
  double arrival = rng.u(4.5, 8.5);
  while (arrival < p.red + p.green) {
    const double acc = rng.u(2, replica%4 == 3 ? 15 : 8);
    double bias = .58*acc*(p.east*rng.normal()+p.north*rng.normal());
    bool longVehicle = rng.unit() < .045;
    cars.push_back({speed, arrival, longVehicle ? rng.u(7,12) : rng.u(3.8,5.3), rng.u(1.3,3.2),
                    rng.u(.65,replica%4==2 ? 2.2 : 1.65), rng.u(.85,1.65),
                    longVehicle ? rng.u(.8,1.4) : rng.u(1.25,2.4), rng.u(1.6,3.1), acc, bias, rng.u(.08,.85),
                    rng.unit() < .7 ? rng.u(.55,1) : 0., rng.gen()});
    arrival += 1.9 - (3600/hourly-1.9)*log(1-rng.unit());
  }
  if (cars.empty()) return;
  int pick = int(rng.unit()*cars.size());
  // One returning commuter is selected before motion, independent of all
  // outcomes. Vehicle size, driving style and compliance persist with
  // visit-specific variation. The other drivers change every visit.
  auto& ego = cars[pick];
  ego.length = profile.u(3.8,5.3);
  ego.reaction = profile.u(.75,replica%4==2 ? 2.0 : 1.55) + rng.u(-.18,.18);
  ego.acceleration = profile.u(1.35,2.25)*rng.u(.9,1.1);
  ego.brake = profile.u(1.75,2.85)*rng.u(.9,1.1);
  ego.obey = profile.unit() < .7 ? rng.u(.55,1.) : 0.;
  State other, s;
  cout << p.stream << ' ' << replica << ' ' << p.onset << ' ' << cars.size();
  run(p,{absent,absent,absent},cars,cap,other,pick).write();
  auto adjusted = run(p,p.adjusted,cars,cap,s,pick);
  if (p.base.change == p.adjusted.change && p.base.begin == p.adjusted.begin &&
      p.base.end == p.adjusted.end) adjusted.write();
  else run(p,p.base,cars,cap,other,pick).write();
  adjusted.write();
  // A measured restart is scoreable even if this car was still clearing
  // the approach when green ended. Never impute the wait of a censored car.
  const bool complete = (s.x <= 0 && s.stopped < 0) || s.restarted >= 0;
  const bool stop = complete && s.stopped >= 0 && s.stopped < p.red &&
                    s.restarted >= p.red && s.restarted-s.stopped >= 2;
  const bool scoreStop = stop && s.stopWait >= 0 && s.stopWait < p.red;
  const bool scoreMoving = complete && s.wait >= 0;
  const bool learn = stop && s.measurement >= 0 && s.near >= 0;
  const double wait = s.stopped < 0 ? 0 : s.restarted-s.stopped;
  const double restart = stop ? s.restarted-p.red : absent;
  cout << ' ' << (learn ? s.measurement : absent)
       << ' ' << (learn && s.restarted >= p.greenReceived+cars[pick].lag ? ceil(s.restarted*2)*.5-p.red : absent)
       << ' ' << (scoreStop ? s.stoppedPrediction : absent)
       << ' ' << (scoreStop ? s.restarted-p.adjusted.change : absent)
       << ' ' << (scoreMoving ? s.distance : absent)
       << ' ' << s.speed << ' ' << (scoreMoving ? wait-s.wait : absent)
       << ' ' << (stop ? s.stoppedAt : absent) << ' ' << restart
       << ' ' << (stop && s.wait >= 0 ? s.wait + p.red-p.adjusted.change : absent)
       << ' ' << (stop ? wait : absent) << ' ' << s.wait
       << ' ' << s.fitsX << ' ' << s.fitsV << ' ' << s.fitsMargin
       << ' ' << int(s.x <= 0 && s.stopped < 0) << '\n';
}

int main(int argc, char** argv) {
  if (argc != 3) return 2;
  const auto seed = stoull(argv[1]);
  const int replicas = stoi(argv[2]);
  Phase p{};
  while (cin >> p.stream >> p.onset >> p.red >> p.green >> p.received >>
         p.greenReceived >> p.east >> p.north >> p.length >> p.turn >> p.greenShare >>
         p.base.change >> p.base.begin >> p.base.end >>
         p.adjusted.change >> p.adjusted.begin >> p.adjusted.end) {
    for (int r=0; r<replicas; r++) episode(p,r,seed);
  }
  return cin.eof() ? 0 : 1;
}
