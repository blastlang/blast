use std::hint::black_box;
use std::time::Instant;

fn step_size() -> u128 {
    let mut best = 0;
    let mut previous = Instant::now();
    for _ in 0..10_000 {
        let now = Instant::now();
        let step = (now - previous).as_nanos();
        if step > 0 && (best == 0 || step < best) {
            best = step;
        }
        previous = now;
    }
    best
}

fn generate(mut state: i64) -> i64 {
    for _ in 0..1_000_000 {
        state = state * 48_271 % 2_147_483_647;
    }
    state
}

fn scan(input: &[i64], low: i64) -> i64 {
    let high = low + 32_768;
    let mut total = 0;
    for &value in input {
        if value >= low && value < high {
            total += value;
        }
    }
    total
}

fn follow(next: &[i64], mut at: i64) -> i64 {
    for _ in 0..524_287 {
        at = next[at as usize];
    }
    at
}

fn update(input: &mut [i64], increment: i64) -> i64 {
    let mut total = 0;
    for value in input {
        *value = *value * 3 + increment;
        total += *value;
    }
    total
}

fn main() {
    let seed: i64 = std::env::args().nth(1).unwrap().parse().unwrap();
    assert!((1..=2_147_483_629).contains(&seed));

    let size: i64 = 262_144;
    let input: Vec<i64> = (0..size).map(|i| (i * 73 + seed) % 65_536).collect();
    let next: Vec<i64> = (0..size).map(|i| (i * 5 + 1) % size).collect();
    let mut changing: Vec<i64> = (0..size).map(|i| (i * 73 + seed) % 65_536).collect();

    println!("clock {}", step_size());
    for sample in 0..18 {
        let initial = seed + sample;
        let low = (seed + sample * 251) % 32_768;
        let start = initial % size;
        let increment = seed % 1000 + sample;

        let a = Instant::now();
        let state = black_box(generate(initial));
        let b = Instant::now();
        let sum = black_box(scan(&input, low));
        let c = Instant::now();
        let index = black_box(follow(&next, start));
        let d = Instant::now();
        let changed = black_box(update(&mut changing, increment));
        let e = Instant::now();

        println!(
            "{sample} {state} {} {sum} {} {index} {} {changed} {}",
            (b - a).as_nanos(),
            (c - b).as_nanos(),
            (d - c).as_nanos(),
            (e - d).as_nanos()
        );
    }
}
