# CP-SAT sobre a mesma rede espaço-tempo do modelo compacto (arcos exportados por exportar.jl).
# Objetivo só com a cobertura ponderada (Σ prio·falta): é o valor a certificar; trânsitos ficam fora.
# Uso: python cpsat.py <dir_dados> <segundos> <threads>
import csv, sys, time
from collections import defaultdict
from ortools.sat.python import cp_model

d, tempo, threads = sys.argv[1], float(sys.argv[2]), int(sys.argv[3])
arcos = list(csv.DictReader(open(f"{d}/arcos.csv")))
meios, areas = {}, {}
for ln in open(f"{d}/meta.txt"):
    c = ln.split()
    if c[0] == "T": T = int(c[1])
    if c[0] == "meio": meios[int(c[1])] = dict(origem=int(c[2]), E=int(c[3]), E0=int(c[4]))
    if c[0] == "area": areas[int(c[1])] = dict(cob=int(c[2]), prio=int(c[3]))

m = cp_model.CpModel()
x = [m.new_bool_var(f"x{a}") for a in range(len(arcos))]
sai, entra = defaultdict(list), defaultdict(list)
porto = defaultdict(list)          # (s, dia) -> arcos em base cobrindo o dia
patr = defaultdict(list)           # (área, dia) -> arcos de patrulha
reparo = defaultdict(list)
for a, r in enumerate(arcos):
    s, i, j, t, t2 = (int(r[k]) for k in ("s", "i", "j", "t", "t2"))
    sai[s, i, t].append(x[a])
    if t2 < T: entra[s, j, t2].append(x[a])
    if r["porto"] == "1":
        for dia in range(t, t2): porto[s, dia].append(x[a])
    if r["area"] != "0": patr[int(r["area"]), t].append(x[a])
    if r["reparo"]: reparo[r["reparo"]].append(x[a])

for (s, i, t), out in sai.items():   # conservação de fluxo
    m.add(sum(out) - sum(entra[s, i, t]) == int(t == 0 and i == meios[s]["origem"]))
for v in reparo.values():            # reparos obrigatórios
    m.add_exactly_one(v)
for s, me in meios.items():          # autonomia: toda janela de E+1 dias tem dia em base
    if me["E0"] < T: m.add_bool_or([v for dia in range(me["E0"] + 1) for v in porto[s, dia]])
    for w in range(T - me["E"]):
        m.add_bool_or([v for dia in range(w, w + me["E"] + 1) for v in porto[s, dia]])
falta = {}
for k, ar in areas.items():          # cobertura
    for dia in range(T):
        f = falta[k, dia] = m.new_int_var(0, ar["cob"], f"f{k}_{dia}")
        m.add(f + sum(patr[k, dia]) >= ar["cob"])
obj = sum(ar["prio"] * falta[k, dia] for k, ar in areas.items() for dia in range(T))
m.minimize(obj)

dica = [r["dica"] == "1" for r in arcos]
for a, v in enumerate(x): m.add_hint(v, dica[a])
cob_dica = {(k, dia): sum(dica[a] for a, r in enumerate(arcos) if r["area"] == str(k) and int(r["t"]) == dia)
            for k in areas for dia in range(T)}
for (k, dia), f in falta.items(): m.add_hint(f, max(0, areas[k]["cob"] - cob_dica[k, dia]))
print("objetivo da dica:", sum(areas[k]["prio"] * max(0, areas[k]["cob"] - c) for (k, _), c in cob_dica.items()), flush=True)

solver = cp_model.CpSolver()
solver.parameters.max_time_in_seconds = tempo
solver.parameters.num_workers = threads
solver.parameters.log_search_progress = True
solver.parameters.log_to_stdout = False
solver.log_callback = lambda s: print(s, flush=True)
t0 = time.time()
st = solver.solve(m)
print(f"STATUS {solver.status_name(st)} | objetivo {solver.objective_value} | limitante {solver.best_objective_bound} | {time.time()-t0:.0f} s", flush=True)
if st in (cp_model.OPTIMAL, cp_model.FEASIBLE):
    with open(f"{d}/solucao_cpsat.txt", "w") as io:
        io.write(f"# CP-SAT: status={solver.status_name(st)} objetivo={solver.objective_value} limitante={solver.best_objective_bound}\n")
        for a, r in enumerate(arcos):
            if solver.value(x[a]): io.write(" ".join(r[k] for k in ("s", "i", "j", "t", "t2", "tipo")) + "\n")
