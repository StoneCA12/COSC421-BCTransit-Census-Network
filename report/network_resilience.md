# Centrality, structural vulnerability and Sunday resilience

Kaedyn Hindley · COSC 421 BC Transit network project · Research questions 1, 3 (network side) and 4

Representative days: Tuesday 2026-11-17 (weekday) and Sunday 2026-11-15, as in the baseline. All numbers come from the
scripts listed in [Reproducing the results](#8-reproducing-the-results).

## Summary

- **Two data issues change the picture, so both are corrected here.** The 40 m same-name stop merge never links the bays
  of an exchange ("Orchard Park Exchange Bay C" and "Bay D" are 14 m apart but are different nodes), so routes that use
  different bays never meet. In Kelowna *every* disconnection, on both days, is between bays 14–65 m apart. Adding
  walking links between the bays of each exchange makes Kelowna fully connected on both days (reachable stop pairs: 82%
  → 100% on the weekday, 41% → 100% on Sunday). Separately, Vernon's GTFS feed also carries the Shuswap (Salmon Arm)
  system, which shares no stop with Vernon on the study days; all Vernon results use Vernon's own 268-stop system.
- **Centrality.** Vernon is a hub-and-spoke system: Downtown Exchange lies on 77% of all shortest paths (Freeman
  betweenness centralization 0.68). Kamloops (0.28) and Kelowna (0.20) are far more distributed. Service frequency and
  betweenness are only weakly related (Spearman 0.19–0.51), so the busiest stops are usually not the structural
  bottlenecks.
- **Structural vulnerability (RQ1).** The critical stops are Kelowna's Highway 97 bridge corridor (Queensway Exchange,
  Westside Rd and Westlake-Hudson stations, Boucherie Mountain Exchange; closing any one breaks the directed path for
  21% of ordered stop pairs, mainly trips out of West Kelowna, although the network stays weakly connected), Vernon's
  Downtown Exchange (69%) and two Kamloops cut stops that are the only way into areas of 76–79 stops (26–28%).
  The top 5% of stops by betweenness disconnect 2.3–2.9 times as many pairs as typical (middle-50%) stops and cost
  2.6–3.3 times as much travel-time efficiency. Removing the 2% of stops with the highest (recomputed) betweenness
  leaves only 9–15% of stop pairs connected, against 71–78% when the same number of random stops is lost.
- **Sunday resilience (RQ3).** Sunday runs 42–46% of weekday trips and 50–66% of the average hourly frequency, and serves
  84–96% of stops. Once exchange bays are linked, *every* pair of Sunday-served stops is still connected in all three
  systems: the stops Sunday drops are low-frequency, low-betweenness stops at the network edge, and dropping them is far
  less damaging than losing as many random stops (96–100% of pairs kept, against 9–48%). The costs show up as longer
  paths (a quarter of Kamloops stop pairs are at least 25% slower) and, in Kamloops, much greater dependence on one
  downtown hub (centralization 0.28 → 0.44), which makes its Sunday network the most fragile of the three.
- **Neighbourhood accessibility.** Population-weighted retention, Σ(population × Sunday access) / Σ(population ×
  weekday access) over DAs, is 45% in Kelowna, 53% in Kamloops and 59% in Vernon (exchange-linked, weekday base). As published in 03 these are 33%, 55% and 72%; the
  exchange-bay artifact depresses Kelowna's published figure. Sunday leaves 10% of Kelowna and 16% of Vernon residents
  (in areas with weekday access) with no access at all, and none in Kamloops. Descriptively, losses are *not*
  concentrated in lower-income neighbourhoods.
- **Cross-city comparison (RQ4).** Structure explains *how* each system loses on Sunday better than *how much* it keeps.
  Kamloops' route overlap (35% of links served by two or more routes) lets it keep 96% of stops with half its routes, at
  the cost of detours and hub dependence; Vernon's hub-and-spoke design keeps its core and most of its service but
  strands whole spokes; Kelowna's distributed, redundant network does not protect it from the deepest frequency cuts.
  The ranking of accessibility retained follows the share of hourly frequency retained (Vernon 66% > Kamloops 53% >
  Kelowna 50%). With three cities this is a descriptive comparison, not a statistical test.

## 1. Networks analysed

The inputs are the merged stop networks in `data/processed/merged/` (a directed edge joins consecutive stops of a
scheduled trip; edge cost = mean scheduled travel time; edge weight = trips per hour). Two adjustments were needed.

**Exchange bays.** The merge rule joins stops with the *same name* within 40 m, so the bays of an exchange (named
"… Bay A", "… Bay B") stay separate nodes and no path can transfer between them. This is what fragments Kelowna:

| System | Stops, weekday / Sunday | Exchanges with bays | Bay pairs linked | Reachable pairs, weekday: service → exchange-linked | Sunday: service → exchange-linked |
|---|---:|---:|---:|---:|---:|
| Kelowna | 854 / 719 | 10 | 130 | 81.8% → 100.0% | 40.5% → 100.0% |
| Kamloops | 533 / 510 | 4 | 59 | 99.25% → 99.25% | 100.0% → 100.0% |
| Vernon | 268 / 231 | 0 | 0 | 100.0% → 100.0% | 100.0% → 100.0% |

Kamloops is the one system that is not fully connected after the bay fix: on the weekday, 99.25% of ordered stop pairs
are reachable in both versions, because four stops can either not be reached from the rest of the network or not reach
it (see [Limitations](#7-limitations)). Its Sunday network is fully connected.

Because of the bay artifact, every analysis is run on two versions of each network:

- **Service network**: the merged network unchanged (what the baseline and the accessibility index use).
- **Exchange-linked network**: the same, plus two-way walking links between stops that share an exchange name when at
  least one of them is a lettered or numbered bay and they are within 200 m (the widest exchange is 159 m across). A link
  costs its walking time at 1.2 m/s. The rule matches only a trailing "Bay A"/"Bay 12", so "Richter St at Bay Ave" is not
  linked. The added links are listed in `data/processed/centrality/exchange_links.csv`.

Frequency measures (degree, strength, PageRank) always use bus links only. Path measures (reachability, betweenness,
closeness, efficiency) use every link of the version analysed. Headline results use the exchange-linked network, because
its connections are ones passengers can actually make; service-network values are reported alongside where they differ.
In Vernon the two versions are identical.

**Vernon's own system.** Vernon's feed also contains the Shuswap Regional system (routes 21–25 and 41–43 around Salmon
Arm). Its only link to Vernon, route 41 to Enderby, runs on Wednesdays only (four trips), so on the study days its 95
weekday stops (63 on Sunday) form a separate network. Kept in, it caps Vernon's reachable pairs at 61% and dilutes every
normalised measure: Downtown Exchange's share of shortest paths would read 42% instead of 77%. Each city is limited to
its own system, defined as the largest connected component of its weekday exchange-linked network, which keeps every
Kelowna and Kamloops stop (`system_scope.csv`). Vernon's system has 12 weekday routes and 310 trips; the baseline's 17
routes and 363 trips include Shuswap.

**Measures.** Betweenness counts shortest travel-time paths through a stop (normalised by (n−1)(n−2), so it is the share
of all ordered stop pairs whose shortest path passes through it). Damage from a disruption is measured among the stops
that *remain*, so losing a removed stop's own trips is not counted:

- **Connected pairs kept**: the share of previously connected ordered stop pairs that still have a directed path.
  Pairs are ordered (A → B and B → A count separately), so a "disconnected" pair has lost its directed path in that
  direction. It is not necessarily physically cut off: the reverse trip may still exist, and the surviving graph can
  remain weakly connected.
- **Efficiency kept**: the share of the sum of 1 / travel time kept, which also registers detours.

Service-network centralities reproduce the baseline's `node_metrics.csv` exactly (largest relative difference 4.5e-15,
after rescaling Vernon's stop-count normalisation).

## 2. Centrality and hub concentration

| System | Day | Betweenness centralization (service) | Paths through top stop | Top-5 share of betweenness | Betweenness Gini | Cut stops |
|---|---|---:|---:|---:|---:|---:|
| Kelowna | weekday | 0.20 (0.23) | 24% | 3.8% | 0.46 | 2.8% |
| Kelowna | Sunday | 0.19 (0.15) | 23% | 3.7% | 0.43 | 3.1% |
| Kamloops | weekday | 0.28 (0.37) | 34% | 5.0% | 0.48 | 3.9% |
| Kamloops | Sunday | 0.44 (0.53) | 51% | 5.5% | 0.49 | 5.7% |
| Vernon | weekday | 0.68 (0.68) | 77% | 8.5% | 0.37 | 1.9% |
| Vernon | Sunday | 0.68 (0.68) | 78% | 8.0% | 0.29 | 1.3% |

Exchange-linked values; the service network's centralization is in brackets. Centralization is Freeman's, scaled so a
star scores 1. Cut stops are articulation points of the undirected footprint.

### Degree

Degree counts bus links only (walking links excluded), so it is the same in both versions of a network.

| System | Day | Mean in- (= out-) degree | Mean total degree | Median / max total degree | Stops with one link in and one out | Stops with total degree ≥ 4 |
|---|---|---:|---:|---:|---:|---:|
| Kelowna | weekday | 1.27 | 2.54 | 2 / 10 | 73% | 21% |
| Kelowna | Sunday | 1.23 | 2.45 | 2 / 10 | 76% | 18% |
| Kamloops | weekday | 1.28 | 2.56 | 2 / 9 | 70% | 17% |
| Kamloops | Sunday | 1.19 | 2.38 | 2 / 9 | 81% | 14% |
| Vernon | weekday | 1.16 | 2.32 | 2 / 15 | 85% | 9% |
| Vernon | Sunday | 1.11 | 2.23 | 2 / 14 | 90% | 6% |

Every directed link adds one to a stop's out-degree and one to another stop's in-degree, so mean in-degree = mean
out-degree = links / stops, and mean total degree is twice that. A stop in the middle of a one-way line has exactly one
link in and one out (total degree 2), so **an average just above 2 means these are mostly chains of single-route
stops**: each stop has on average only 1.1–1.3 scheduled next stops. Only 9–21% of stops are branch points or route
crossings (total degree 4 or more), and under 1% are terminals with no link in or no link out. Vernon has the
lowest average degree (2.32) and the highest share of simple line stops (85%), consistent with its hub-and-spoke design.
Kelowna and Kamloops have more junctions (2.54–2.56). Sunday lowers the average degree in every system as branches stop
running, and most of all in Kamloops (2.56 → 2.38), where routes are consolidated. The median is 2 in every network, and
the average says little about the hubs, which are better described by the maximum and the stops below.

Highest-degree stops on the weekday (top 5 by total degree; every stop tied at the cut-off is kept, so a list can be
longer than five):

| System | Rank | Stop | In / out | Total degree | Frequency rank | Betweenness rank (exchange-linked) |
|---|---:|---|---:|---:|---:|---:|
| Kelowna | 1 | Acland Rd at Old Vernon Rd | 5 / 5 | 10 | 1 | 6 |
| Kelowna | 1 | Springfield Rd at Barlee Rd | 5 / 5 | 10 | 2 | 2 |
| Kelowna | 3 | Innovation Dr at Airport Way | 3 / 4 | 7 | 16 | 269 |
| Kelowna | 3 | Lequime Rd at Gordon Dr | 4 / 3 | 7 | 73 | 79 |
| Kelowna | 3 | Ross Rd at Daimler Dr | 3 / 4 | 7 | 184 | 288 |
| Kamloops | 1 | Campus Dr at WolfPack Rd | 3 / 6 | 9 | 1 | 40 |
| Kamloops | 1 | 6th Ave at Victoria St | 2 / 7 | 9 | 2 | 4 |
| Kamloops | 1 | Columbia St at 3rd Ave | 4 / 5 | 9 | 11 | 6 |
| Kamloops | 4 | Columbia St W at Greenstone Dr | 3 / 5 | 8 | 8 | 11 |
| Kamloops | 5 | Summit Dr at Notre Dame Dr | 4 / 3 | 7 | 7 | 36 |
| Vernon | 1 | Downtown Exchange | 8 / 7 | 15 | 1 | 1 |
| Vernon | 2 | 30 Ave & 35 St | 3 / 4 | 7 | 2 | 2 |
| Vernon | 3 | 34 St & 24 Ave | 3 / 3 | 6 | 3 | 12 |
| Vernon | 3 | 48th & 29th | 3 / 3 | 6 | 5 | 4 |
| Vernon | 3 | 29th St & 39th Ave | 3 / 3 | 6 | 5 | 3 |

The service network is used here, the betweenness rank comes from the exchange-linked network, and rank ties share the
lowest rank. Kelowna and Kamloops have no high-degree exchange because their exchanges are split into bays, each served
by only a few routes. Their highest-degree stops are instead street junctions where several routes diverge. Some of
these junctions are also structural bottlenecks (Springfield Rd at Barlee Rd, 6th Ave at Victoria St), but others are
not (Innovation Dr at Airport Way and Ross Rd at Daimler Dr rank below 250th by betweenness). Vernon's Downtown Exchange
is a single node and has twice the degree of any other stop. Sunday lists, including the ties, are in
`data/processed/centrality/top_degree_stops.csv`: on Sunday, Vernon has 11 stops tied at fourth place with degree 4.

Highest-betweenness stops on the weekday (exchange-linked), with their frequency rank among all stops:

| System | Stop | Paths through it | Trips/h | Frequency rank |
|---|---|---:|---:|---:|
| Kelowna | Queensway Exchange Bay B | 23.6% | 8.2 | 86 |
| Kelowna | Boucherie Mountain Exchange Bay A | 21.9% | 6.7 | 126 |
| Kelowna | Queensway Exchange Bay A | 21.3% | 6.6 | 132 |
| Kamloops | Fortune Dr at Spruce Ave | 34.0% | 8.4 | 41 |
| Kamloops | Fortune Dr at Holly Ave | 30.7% | 8.4 | 41 |
| Kamloops | Seymour St at 4th Ave | 30.7% | 27.2 | 3 |
| Vernon | Downtown Exchange | 76.9% | 24.9 | 1 |
| Vernon | 30 Ave & 35 St | 38.0% | 12.8 | 2 |
| Vernon | 29th St & 39th Ave | 30.8% | 9.0 | 5 |

- **Kelowna's backbone is the Highway 97 bridge corridor.** In the exchange-linked network the top stops are the stations
  between Queensway Exchange (downtown) and the Boucherie Mountain and Westbank exchanges, the only route between West
  Kelowna and the rest of the system. Without bay links the picture shifts: the top stop becomes Rutland Exchange Bay D,
  whose removal disconnects nothing, and RapidBus stations along Harvey Ave look like bottlenecks (19% of pairs each)
  only because transfers at the exchanges are missing; with bays linked they cut 0.5%.
- **Frequency is not structure.** Spearman correlations between total strength (trips/h) and betweenness are 0.51
  (Kelowna), 0.38 (Kamloops) and 0.19 (Vernon); between degree and betweenness, 0.21–0.31. Frequency tracks
  frequency-weighted PageRank (0.48–0.70) much better than it tracks betweenness. Only in Vernon is the busiest stop also
  the bottleneck.
- **Sunday changes Kamloops' hub structure most.** Kelowna's ten top stops are identical on both days (rank correlation
  0.86). In Kamloops only three of the weekday top ten remain top ten on Sunday, and the downtown stop Seymour St at 4th
  Ave carries 51% of all shortest paths (34% for the weekday top stop). Vernon was already concentrated and stays so.

Full stop-level results, including closeness, harmonic centrality, PageRank and ranks, are in
`data/processed/centrality/stop_centrality.csv`.

## 3. Structural vulnerability (RQ1)

A disruption is modelled by deleting a stop and all of its links: buses cannot pass through it, as with a closed
exchange or a blocked intersection. Every stop was removed on its own; exchanges were also closed as a whole; and stops
were removed in sequence to compare targeted and random losses.

### 3.1 Which stops are critical

![Critical stops](../figures/resilience/critical_stops.png)

Most damaging single stops (weekday, exchange-linked):

| System | Stop | Pairs disconnected | Efficiency lost | Betweenness rank | Frequency rank |
|---|---|---:|---:|---:|---:|
| Kelowna | Queensway Exchange Bay B | 21.3% | 11.2% | 1 | 86 |
| Kelowna | Boucherie Mountain Exchange Bay A | 20.9% | 10.9% | 2 | 126 |
| Kelowna | Hwy 97 at Westside Rd Stn | 20.8% | 11.1% | 4 | 117 |
| Kamloops | Falcon Rd at Oriole Rd | 27.7% | 14.2% | 4 | 110 |
| Kamloops | Flamingo Rd at Highland Rd | 26.0% | 13.2% | 7 | 110 |
| Kamloops | Battle St at 12th Ave | 20.4% | 11.1% | 5 | 49 |
| Vernon | Downtown Exchange | 69.0% | 50.4% | 1 | 1 |
| Vernon | 27 Ave & 37 St | 24.1% | 16.8% | 5 | 24 |
| Vernon | 34 St & 24 Ave | 18.2% | 14.4% | 12 | 3 |

Closing a whole exchange (all of its bays):

| System | Exchange | Bays | Pairs disconnected | Efficiency lost |
|---|---|---:|---:|---:|
| Kelowna | Queensway | 10 | 45.0% | 26.3% |
| Kelowna | Boucherie Mountain | 6 | 23.4% | 13.7% |
| Kelowna | Westbank | 4 | 18.0% | 11.4% |
| Kamloops | North Shore | 6 | 40.7% | 24.4% |
| Kamloops | Lansdowne | 8 | 10.7% | 10.5% |
| Vernon | Downtown Exchange | 1 | 69.0% | 50.4% |

- **Kelowna.** The five most damaging stops are all on the bridge corridor: Queensway Exchange Bay B, the two Westside
  Rd stations, Westlake-Hudson station and Boucherie Mountain Exchange Bay A. Closing any one breaks the directed path
  for about 21% of ordered pairs, but it does not physically isolate West Kelowna: the surviving network stays weakly
  connected, and every lost pair loses only one direction of travel. About 250 stops, mostly in West Kelowna, fall out
  of the largest strongly connected component. The rest of the system can still reach almost all of them (98–99%), but
  only 1–2% of them can still reach the rest. In effect, the corridor is the only scheduled way out of West Kelowna in
  one direction. Closing all of Queensway or Westbank Exchange, by contrast, does split the network into separate
  pieces (two and three weak components).
- **Vernon** has a single point of failure in Downtown Exchange. Its run of 27 Ave stops lies on a one-way segment with no
  alternative path, so closing any of them disconnects 18–24% of pairs.
- **Kamloops.** Falcon Rd at Oriole Rd and Flamingo Rd at Highland Rd are cut stops: each is the only way into an area of
  76–79 stops. North Shore Exchange matters as a whole, though no single bay disconnects more than 6% of pairs.

### 3.2 High-centrality versus ordinary stops

Mean damage when one stop is removed, by its weekday betweenness (exchange-linked):

| System | Top 5% of stops | Middle 50% of stops | Ratio | Top 10 vs all other stops | Efficiency-loss ratio, top 5% / middle 50% | Spearman: betweenness vs efficiency lost |
|---|---:|---:|---:|---:|---:|---:|
| Kelowna | 3.4% | 1.3% | 2.7× | 11.3× | 2.6× | 0.62 |
| Kamloops | 8.4% | 2.9% | 2.9× | 3.4× | 3.3× | 0.71 |
| Vernon | 14.3% | 6.2% | 2.3× | 2.4× | 3.3× | 0.84 |

The first three columns are pairs disconnected. Damage rises steadily with betweenness (bottom 25%, middle 50%, 75th–95th
percentile, top 5%: Kelowna 0.4%, 1.3%, 1.5%, 3.4%; Kamloops 0.5%, 2.9%, 6.3%, 8.4%). On Sunday the gap widens to
3.5–4.6× because fewer alternative paths remain. In the service network the ratios are 2.3–4.8×.

These networks have little redundancy: 84% of Kelowna's stops, 87% of Kamloops' and 96% of Vernon's disconnect at least
one pair when removed on their own, because most stops lie on a single route in a single direction. Most such losses
are small (the median stop costs 0.7–3.9% of efficiency). The disconnections that matter are concentrated in the few
high-betweenness corridor and hub stops.

### 3.3 Cumulative disruption

![Attack curves](../figures/resilience/attack_curves.png)

Connected pairs kept after removing a share of stops (exchange-linked). R10 is the mean over removals of 1%, 2%, …, 10%
of stops; 1 would mean no damage.

| System | Order of removal | 1% removed | 2% removed | 5% removed | R10 |
|---|---|---:|---:|---:|---:|
| Kelowna | highest betweenness, recomputed | 51% | 12% | 2% | 0.08 |
| Kelowna | busiest stops (frequency) | 86% | 55% | 44% | 0.46 |
| Kelowna | random (mean of 100) | 89% | 78% | 53% | 0.52 |
| Kamloops | highest betweenness, recomputed | 58% | 15% | 3% | 0.10 |
| Kamloops | busiest stops (frequency) | 61% | 35% | 22% | 0.27 |
| Kamloops | random (mean of 100) | 86% | 71% | 44% | 0.46 |
| Vernon | highest betweenness, recomputed | 15% | 9% | 3% | 0.04 |
| Vernon | busiest stops (frequency) | 21% | 18% | 9% | 0.10 |
| Vernon | random (mean of 100) | 82% | 71% | 42% | 0.44 |

- **Answer to RQ1.** Losing 2% of stops (17 in Kelowna, 11 in Kamloops, 5 in Vernon) chosen by betweenness leaves 9–15% of
  pairs connected; losing the same number at random leaves 71–78%. Targeted removal disconnects 2.9–4.1 times as many
  pairs at this scale, and its R10 is 4.7–10 times lower. Random orders use the same seed in both network versions, so
  the service and exchange-linked results are paired.
- Recomputing betweenness after each removal matters: in the initial ranking many of the top stops sit on the same
  corridor, so removing them in that order wastes removals on an already broken line (Kelowna R10 0.30 with the initial
  ranking, against 0.08 recomputed).
- Targeting the busiest stops is only slightly worse than random in Kelowna, because its busiest stops are not its
  bottlenecks. In Vernon, the busiest stop *is* the bottleneck, so any targeted order is devastating.
- In the service network, Kelowna looks more fragile (targeted R10 0.04), because West Kelowna's routes are already cut
  off at the unlinked bays.

## 4. Sunday resilience (RQ3, network side)

Every Sunday stop is also a weekday stop, so both days are measured on the weekday stop set: a stop with no Sunday
service counts as unreachable.

![Sunday retention](../figures/resilience/sunday_retention.png)

| System | Routes (wk / Sun) | Trips kept | Hourly frequency kept | Stops kept | Links kept | Pairs kept: service / exchange-linked | Pairs among Sunday stops: service / exchange-linked | Efficiency kept | Pairs ≥25% slower |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Kelowna | 30 / 23 | 42% | 50% | 84% | 81% | 35% / 71% | 50% / 100% | 74% | 5% |
| Kamloops | 26 / 13 | 44% | 53% | 96% | 89% | 92% / 92% | 100% / 100% | 79% | 25% |
| Vernon | 12 / 10 | 46% | 66% | 86% | 83% | 74% / 74% | 100% / 100% | 77% | 9% |

Hourly frequency is retained better than trips because the Sunday operating day is shorter (Kelowna 18.3 h vs 20.4 h;
Vernon 11.2 h vs 16.0 h). Efficiency and the slower-pair share are for the exchange-linked network; slower pairs are
counted among stop pairs connected on both days.

### 4.1 Sunday cuts coverage and speed, not connectivity

- **With exchange bays linked, every pair of Sunday-served stops stays connected in all three systems.** The Sunday loss
  of connected pairs (Kelowna 71%, Vernon 74%, Kamloops 92% kept) is entirely the stops that lose service.
- **Kelowna's apparent Sunday collapse is the bay artifact.** In the service network Kelowna keeps only 50% of
  connections among its Sunday stops and splits into five pieces. The services that join these areas to the rest through
  shared stops do not run on Sunday, so the only remaining connections are transfers between unlinked bays. That isolates
  two West Kelowna areas, the Mission and the KLO Road/McCulloch route.
- **The decomposition separates stop loss from link changes** (exchange-linked; pairs / efficiency among Sunday-served
  stops):

| System | Weekday network minus the stops Sunday drops | Actual Sunday network |
|---|---|---|
| Kelowna | 96.0% / 96.8% | 100% / 96.4% |
| Kamloops | 100% / 97.3% | 100% / 85.9% |
| Vernon | 100% / 98.3% | 100% / 89.9% |

  Dropping the unserved stops barely affects the rest. Most of the efficiency lost among served stops comes from links
  that do not run on Sunday, which force detours. This is clearest in Kamloops, which consolidates 26 routes into 13
  (median path 9% slower; 25% of pairs at least 25% slower).

### 4.2 The stops Sunday drops are peripheral

| System | Stops dropped | Pairs kept among remaining stops: Sunday's drops | Random drops of as many stops, mean (5–95%) | Highest-betweenness drops |
|---|---:|---:|---:|---:|
| Kelowna | 135 (16%) | 96.0% | 8.7% (4.4–15.5%) | 7.0% |
| Kamloops | 23 (4%) | 100% | 47.9% (33.5–63.7%) | 36.0% |
| Vernon | 37 (14%) | 100% | 12.6% (3.9–22.0%) | 4.8% |

Exchange-linked; 500 random draws. Sunday's actual drops keep at least as many pairs connected as every one of the 500
random draws. Random scattered losses are
not how agencies cut service, so this does not show that the cuts were chosen well; it shows that whole branches were
dropped rather than links in the middle of corridors. The dropped stops are the low-frequency, low-betweenness edge of
each network:

| System | Weekday frequency, dropped vs kept (median trips/h) | Weekday betweenness, dropped vs kept (median) | Top-5% betweenness stops still served | Bottom-25% stops still served |
|---|---:|---:|---:|---:|
| Kelowna | 1.18 vs 3.23 (p < 1e-39) | 0.016 vs 0.027 (p = 2e-7) | 100% | 79% |
| Kamloops | 0.40 vs 3.67 (p = 5e-10) | 0.019 vs 0.037 (p = 0.002) | 96% | 90% |
| Vernon | 0.62 vs 2.75 (p = 1e-22) | 0.044 vs 0.079 (p = 2e-7) | 92% | 63% |

Wilcoxon rank-sum tests; exchange-linked betweenness. For stops still served on Sunday the median frequency kept is
56% (Kelowna), 53% (Kamloops) and 66% (Vernon).

### 4.3 Sunday networks are more hub-dependent and more fragile

| System | Betweenness centralization, wk → Sun | Top-10 hubs unchanged | Targeted R10, wk → Sun | Random R10, wk → Sun | Independent cycles per 100 stops, wk → Sun | Links served by 2+ routes, wk → Sun |
|---|---:|---:|---:|---:|---:|---:|
| Kelowna | 0.20 → 0.19 | 10 of 10 | 0.08 → 0.06 | 0.52 → 0.51 | 35.6 → 33.4 | 13% → 12% |
| Kamloops | 0.28 → 0.44 | 3 of 10 | 0.10 → 0.05 | 0.46 → 0.35 | 34.1 → 23.9 | 35% → 13% |
| Vernon | 0.68 → 0.68 | 4 of 10 | 0.04 → 0.05 | 0.44 → 0.40 | 14.2 → 10.0 | 12% → 12% |

Kamloops loses most of its redundancy on Sunday: the overlapping routes that gave alternatives on weekdays are
consolidated. Its Sunday network is the most fragile of the three to random disruption (R10 0.35) and, narrowly, to
targeted disruption. A single
closure at McGill Rd at Summit Dr or Seymour St at 4th Ave would disconnect 36% or 31% of Sunday stop pairs. Kelowna's
Sunday structure is nearly unchanged. Vernon stays a hub-and-spoke system: closing Downtown Exchange on a Sunday would
disconnect 72% of stop pairs.

### 4.4 Neighbourhood accessibility on Sunday

The accessibility index from 03 (A = Σ frequency × reachability × distance decay over stops within 800 m) was recomputed
exactly as published (largest difference 1.1e-10) and then changed one step at a time. For each system, **population-
weighted retention** is

  retention = Σ (population<sub>i</sub> × Sunday access<sub>i</sub>) / Σ (population<sub>i</sub> × weekday access<sub>i</sub>)

summed over the system's DAs *i* with a known population and weekday access above zero. A DA with no weekday access
adds nothing to the denominator, and it has no Sunday access either, so it does not change the ratio. This is not the
mean of DA-level ratios: DAs with more residents and more weekday access count for more.

| System | As published (03) | Own system only | Weekday reachability base | Exchange-linked | Residents losing at least half | Residents losing all access |
|---|---:|---:|---:|---:|---:|---:|
| Kelowna | 33% | 33% | 28% | **45%** | 80% | 10.3% |
| Kamloops | 55% | 55% | 53% | **53%** | 45% | 0% |
| Vernon | 72% | 68% | 59% | **59%** | 42% | 16.2% |

The first four columns are population-weighted retention, as defined above. The last two columns use the exchange-linked
version and are shares of residents of DAs with weekday access, not of all residents (Vernon's study area has many rural
DAs with no weekday access; see [Limitations](#7-limitations)).

- **Own system only**: removes Shuswap stops and the 33 Salmon Arm-area DAs from Vernon (177 → 144 DAs). This also
  removes 03's seven Vernon DAs with *higher* Sunday than weekday access. They arose because 03 divides reachable stops by
  *that day's* stop count, and Shuswap shrinks more on Sunday, so Vernon stops reached a larger share of the smaller
  Sunday feed.
- **Weekday reachability base**: counts reachable stops out of the weekday stop count on both days, so stops without
  Sunday service count as lost destinations rather than shrinking the denominator.
- **Exchange-linked**: reachability through exchange bays. This adds 17 points to Kelowna, whose Sunday reachability in
  03 is cut by the bay artifact.

Descriptive split by within-city income tercile (exchange-linked; not adjusted for density):

| System | Accessibility kept: lower / middle / upper income | Residents with weekday access losing all access: lower / middle / upper |
|---|---:|---:|
| Kelowna | 45% / 45% / 41% | 7.6% / 0% / 27.6% |
| Kamloops | 55% / 54% / 48% | 0% / 0% / 0% |
| Vernon | 59% / 54% / 66% | 15.0% / 29.3% / 0% |

Lower-income DAs keep as much accessibility as the others or more. In Kelowna and Kamloops the upper-income tercile
keeps the least, and 28% of Kelowna's upper-income residents lose all Sunday access; in Vernon the middle tercile fares
worst. The density-adjusted equity analysis is Emmanuel's; these figures are a starting point.

## 5. Cross-city comparison (RQ4)

Weekday structure (exchange-linked) against Sunday outcomes:

| Dimension | Indicator | Kelowna | Kamloops | Vernon |
|---|---|---:|---:|---:|
| Hub dependence | Betweenness centralization | 0.20 | 0.28 | 0.68 |
| Hub dependence | Worst single-stop closure (pairs disconnected) | 21% | 28% | 69% |
| Hub dependence | Worst exchange closure (pairs disconnected) | 45% | 41% | 69% |
| Redundancy | Independent cycles per 100 stops | 35.6 | 34.1 | 14.2 |
| Redundancy | Stops in the largest biconnected block | 81% | 74% | 48% |
| Redundancy | Links served by two or more routes | 13% | 35% | 12% |
| Connectivity | Reachable pairs: service / exchange-linked | 82% / 100% | 99.25% / 99.25% | 100% / 100% |
| Connectivity | Mean travel time between connected stops | 39 min | 32 min | 36 min |
| Sunday outcome | Hourly frequency kept | 50% | 53% | 66% |
| Sunday outcome | Stops kept | 84% | 96% | 86% |
| Sunday outcome | Weekday stop pairs still connected | 71% | 92% | 74% |
| Sunday outcome | Travel-time efficiency kept | 74% | 79% | 77% |
| Sunday outcome | Neighbourhood accessibility kept (population-weighted retention) | 45% | 53% | 59% |
| Sunday outcome | Residents with weekday access losing all access | 10% | 0% | 16% |
| Sunday structure | Betweenness centralization on Sunday | 0.19 | 0.44 | 0.68 |
| Sunday structure | Targeted robustness R10 on Sunday | 0.06 | 0.05 | 0.05 |

All indicators, with ranks, are in `data/processed/cross_city/cross_city_comparison.csv`.

**Do hub dependence, redundancy and connectivity explain Sunday retention?** Partly. Each explains a different kind of
loss:

- **Connectivity does not separate the systems once the bay artifact is removed.** Kelowna and Vernon are fully
  connected on both days, and Kamloops is fully connected on Sunday and nearly so on the weekday (99.25% of ordered
  pairs reachable, with four stops outside its largest strongly connected component). In the service network Kelowna would look like the system that falls apart on Sunday; that is a construction
  artifact, not a finding.
- **Route-overlap redundancy goes with coverage.** Kamloops has by far the most links served by several routes. On
  Sunday it halves its routes yet keeps 96% of its stops and 92% of its connected pairs, and no resident with weekday
  access loses all of it.
  It pays for this with redundancy: alternatives disappear, paths lengthen and the network concentrates on downtown,
  becoming the most fragile Sunday network.
- **Hub dependence goes with all-or-nothing losses.** Vernon is the most hub-dependent and least redundant system. Only
  48% of its stops are in its largest biconnected block; the rest sit in route loops attached to the network through
  five cut stops, Downtown Exchange chief among them. Sunday keeps the hub and most of the
  frequency (66%, the most of the three), so average accessibility holds up best. But when a spoke is not served, its
  neighbourhoods have no alternative: 16% of residents with weekday access lose all Sunday access, the most of the
  three.
- **Low hub dependence did not protect Kelowna.** Kelowna is the least centralized and among the most cyclic systems,
  and its Sunday backbone is unchanged, yet it keeps the least: 42% of trips, 50% of hourly frequency, 84% of stops and
  45% of accessibility. Its losses come from service levels, not structure.
- **Accessibility follows frequency.** The ranking of accessibility kept (Vernon > Kamloops > Kelowna) matches the
  ranking of hourly frequency kept, and not the ranking on any structural measure. Structure decides where the losses
  fall (whole spokes in Vernon, longer trips in Kamloops, both thinner service and lost stops in Kelowna); the size of the
  Sunday service decides how large they are.

## 6. Implications for the rest of the project

- **Network construction (Bao).** Linking exchange bays takes one small, self-contained rule (`exchange_links()` in
  `R/lib/network_resilience.R`); without it, connectivity in Kelowna and anything built on reachability is understated.
  Vernon's networks should exclude or label the Shuswap routes. `system_stop_ids()` does this without changing the
  merged files.
- **Accessibility index (Mridul).** Two changes are worth considering: count reachability out of the weekday stop count
  on both days, and use exchange-linked reachability. Drop-in values are in the `weekday_exchange_fixed` and
  `sunday_exchange_fixed` columns of `data/processed/sunday/da_accessibility_variants.csv` (keyed by city and dauid,
  with an `in_system` flag for Vernon).
- **Equity and improvement scenarios (Emmanuel).** Candidate targets from the structural results:
  - Kelowna's bridge corridor: the only link to West Kelowna; any one station disconnects 21% of pairs.
  - Vernon's Downtown Exchange: a single point of failure.
  - Vernon's Sunday spokes: 16% of residents with weekday access lose all Sunday access.
  - Kamloops' Sunday route consolidation: longer paths and a 0.44-centralized network. A cross-town Sunday link that
    bypasses Seymour St at 4th Ave would directly reduce that hub dependence.

  The descriptive income split above points away from lower-income concentration. The density-adjusted models will
  confirm or overturn that.

## 7. Limitations

- Removing a stop means nothing can pass through it. A real closure is often bypassed by detours, so single-stop damage
  is an upper bound for closures and a fair measure for blockages.
- Path measures use scheduled in-vehicle time only: no waiting, transfer penalties or timetable coordination. Frequency
  enters through strength, PageRank and the accessibility index, not through path costs.
- Exchange links cover named bays only. Transfers between nearby stops with different names, such as two routes crossing
  at an intersection, are still not linked, so connectivity can remain slightly understated. Four Kamloops weekday stops
  either cannot be reached from the rest of the network or cannot reach it, so they sit outside its largest strongly
  connected component.
- Each day is one representative date. Route 41 and other day-specific services are not represented.
- Random removal is a scattered-failure benchmark. The Sunday null model shows that real service cuts drop whole
  branches; it is not a test of planning quality.
- Merged links record a lower bound on the number of routes, so route overlap is if anything understated.
- The accessibility recomputation keeps 03's assumptions (DA representative points, straight-line distance, 800 m
  cut-off). Rural DAs with no weekday access are a large share of Vernon's study population (44%).
- Three systems allow description, not inference: the cross-city ranks are not statistical evidence.

## 8. Reproducing the results

From the project root, after the baseline (`R/00_run_network_baseline.R`) and Census (`R/03_census_accessibility.R`)
outputs exist:

```sh
Rscript R/00_run_resilience_analysis.R    # runs 05 to 08b; about 30 minutes, almost all in 06
Rscript tests/test_network_resilience.R   # known-answer tests of the library
Rscript tests/validate_resilience_outputs.R
```

Dependencies: R and `igraph`; `07b` also needs `sf` (install it into `.R-library` as described in the README). `07b` reads
03's outputs (`da_accessibility.gpkg`, `da_accessibility.csv`, `node_service_metrics.csv`), not the raw Census files.

| Script | Purpose | Outputs |
|---|---|---|
| `R/lib/network_resilience.R` | shared functions: exchange links, system scope, centrality, removal damage, redundancy | |
| `R/05_centrality_metrics.R` | stop centrality, degree profile and highest-degree stops, concentration, checked against the baseline | `data/processed/centrality/` |
| `R/06_structural_vulnerability.R` | single-stop and exchange closures, attack curves | `data/processed/vulnerability/` |
| `R/07_sunday_resilience.R` | Sunday retention, decomposition, null model, hub stability, stop changes | `data/processed/sunday/` |
| `R/07b_sunday_accessibility.R` | accessibility index variants and income split | `data/processed/sunday/` |
| `R/08_cross_city_comparison.R` | structural indicators and Sunday outcomes per system | `data/processed/cross_city/` |
| `R/08b_resilience_figures.R` | the three figures in this report | `figures/resilience/` |

Checks that run with the analysis:

- service-network centralities match `baseline/node_metrics.csv` (largest relative difference 4.5e-15);
- full-feed trip and route counts match `baseline/network_metrics.csv`;
- the accessibility index reproduces 03's published values (largest difference 1.1e-10);
- `validate_resilience_outputs.R` re-derives the exported reachability, single-stop removals and Sunday retention by
  breadth-first search, independently of the travel-time code used in the analysis, and checks the degree tables
  against the stop-level table.

**Versions and reproducibility.** The published outputs were produced with R 4.5.1 (x86_64-w64-mingw32, Windows),
igraph 2.3.3 and sf 1.1.3. The runner records the versions of each run in `data/processed/resilience_session_info.txt`.
Rerunning with those versions on the same platform reproduces the CSV outputs byte for byte. That guarantee does not
extend to other R, igraph or BLAS versions or to other platforms. Floating-point sums in shortest-path, betweenness and
efficiency calculations can then differ in the last few digits. Values agree to numerical precision, but stops whose
betweenness or damage is tied, or nearly tied, can swap places, which changes a few ranks, top-10 lists and Spearman
correlations slightly. An independent rerun reproduced the main results within numerical precision, but it showed
differences of this kind in some near-tied ranks and correlations. Random removals use fixed seeds and R's default random number generator, so they repeat across
platforms.
