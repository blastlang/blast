# Local transactions and migrations

Use `std:database` for a small typed dataset whose records and schema must change together. A snapshot has a positive schema number, a nonnegative revision and the data. One local file holds the entire snapshot. Choose [streaming](FILES.md#read-a-stream) for a large input and a [store](APPS.md#store-a-value) for an unversioned setting.

## Read without creating a file

Use `readSnapshot<T>(path)` to inspect an existing database. This program prints the available cash or zero when the file is missing.

```blast
import "std:database" { readSnapshot }

type Ledger
  cash: int
  reserve: int
end

const snapshot = readSnapshot<Ledger>(args[0])

print(snapshot?.data.cash ?? 0)
```

The result is `nil` only for a missing file. Invalid data, a negative revision, an unexpected schema or a read error still raises an error. The default schema is 1. After a migration, supply the new type and schema together, as in `readSnapshot<Account>(path, schema: 2)`.

## Commit a change

Save the following as `transfer.blast`, then run `./blast transfer.blast ledger.json` in a scratch directory with the launcher available.

```blast
import "std:database" { database }

type Ledger
  cash: int
  reserve: int
end

func saveOne(balance: Ledger): Ledger
  if balance.cash < 1
    throw "Insufficient cash"
  end

  return balance.with(cash: balance.cash - 1, reserve: balance.reserve + 1)
end

const ledger = database(args[0], Ledger(cash: 5, reserve: 0))
const saved = ledger.transaction(saveOne)

printJSON(saved)
```

The first run prints `{"schema":1,"revision":1,"data":{"cash":4,"reserve":1}}`. Another run transfers one more unit. If the transformation throws, both balances remain unchanged. The initial value is used only to create a missing file at revision zero. `openDatabase<Ledger>(path, 1)` requires an existing file and checks the schema and data.

By default `transaction` calls the transformation once. Cooperating writers compare the exact bytes they read with the file at publication. A conflict raises `database.conflict`. Use `snapshot()` followed by `commit(snapshot, replacement)` when you want to handle a stale edit explicitly. It returns `false` for a conflict. Reload before recomputing a replacement.

### Retry conflicting writes

When a change can safely run again with newer data, give `transaction` a retry limit. This example counts visits, even if another writer increments the counter between the read and the write.

```blast
import "std:database" { database }

const visits = database(args[0], 0)
const saved = visits.transaction(retries: 2) { |count| count + 1 }

print(saved.data)
```

If you only want to record the visit, call `transaction` as a statement. The write still completes before the next statement runs and errors still reach the caller.

```blast
import "std:database" { database }

const visits = database(args[0], 0)

visits.transaction(retries: 2) do |count|
  return count + 1
end
```

Two retries allow up to three attempts. Each retry reads the current snapshot and runs the transformation again. If the third write also conflicts, the call raises `database.conflict`. Negative limits raise `database.invalid-retries` before calling the transformation. With a named function, write `ledger.transaction(saveOne, retries: 2)`.

Keep external effects out of the transformation. A failed publication cannot recall a sent message or a separate file write. Errors from reading, decoding, running your callback or writing the file propagate immediately, even if your callback throws an error named `database.conflict`. A directory sync failure can happen after publication. See [recovery](#recover-after-interruption) before retrying a request.

### Remember a request

The [reservation example](../examples/reserve.blast) keeps a request ID and its receipt in the same transaction. In a fresh directory, try three bookings.

```sh
work="$(mktemp -d)"
./blast build examples/reserve.blast -o "$work/reserve"
"$work/reserve" "$work/show" A 3
"$work/reserve" "$work/show" B 5
"$work/reserve" "$work/show" A 3
```

The first and third commands for request `A` both print `{"request":"A","seats":3,"remaining":21}`. That count records the availability **at booking time**. The two distinct bookings leave 16 seats. Using `A` again with a different seat count raises `show.duplicate`.

`skipUnchanged: true` returns the snapshot read for that attempt when the proposed data equals the current data. It skips publication and leaves the revision unchanged. Other writers can still commit after that read. By default, even an equal replacement advances the revision. Retain receipts as long as clients can repeat requests. This example stores one small show's entire history in insertion order.

### Migrate a conflict handler

Before retry limits, a rejected transaction raised `BLAST_FAILURE` with the message `Transaction conflict. Reload the latest snapshot.`. In this version the message is unchanged and the code is `database.conflict`, even with zero retries. Change handlers that matched the old message to `catch error when error.code === "database.conflict"`. For a project that needs to compile with either version, handle both forms during the transition.

```blast
import "std:database" { database }

func conflict?(error: Error)
  return error.code === "database.conflict" ||
    (error.code === "BLAST_FAILURE" &&
      error.message === "Transaction conflict. Reload the latest snapshot.")
end

const visits = database(args[0], 0)

try
  print(visits.transaction { |n| n + 1 }.data)
catch error when conflict?(error)
  print("Another visitor wrote first.")
end
```

## Change the schema

Save this second program as `upgrade.blast` and run `./blast upgrade.blast ledger.json` against the same file.

```blast
import "std:database" { migrate }

type Ledger
  cash: int
  reserve: int
end

type Account
  available: int
  saved: int
  currency: text
end

func upgrade(old: Ledger): Account
  return Account(available: old.cash, saved: old.reserve, currency: "EUR")
end

const account = migrate<Ledger, Account>(args[0], 1, upgrade)

printJSON(account.snapshot())
```

After one transfer the result is `{"schema":2,"revision":2,"data":{"available":4,"saved":1,"currency":"EUR"}}`. The migration advances one schema and one revision together. Running it again at schema 2 validates the new data and leaves its revision alone. A different version fails. Old writers cannot overwrite the new schema. New code can use `openDatabase<Account>(path, 2)`.

## Recover after interruption

Reopen the file and inspect its schema and revision. The database synchronizes a replacement before publishing it in the same directory, then synchronizes that directory. A stopped writer may leave a private temporary file beside the database. The named database is authoritative. Never promote a leftover file automatically. A `BLAST_COMMIT_UNCERTAIN` error means publication succeeded but directory synchronization failed. Check the recorded operation before retrying a transfer. Applications that retry non-idempotent requests should store the request identifier in the same transaction.

Use regular files in a directory you control on a local filesystem supporting advisory locks, atomic replacement and directory synchronization. Keep backups separately. This protocol covers one file and cooperating processes. It does not provide SQL, cross-machine coordination, recovery from damaged storage or guarantees about a device losing power.

The [database checks](../tests/check-database.sh) interrupt a disposable program midway through a write, after file synchronization and just after publication. They reopen the file after each interruption, check for conflicting writers and inject a failed directory sync. The [transaction program](../tests/runtime/database.blast) also covers a failed debit and an invalid migration.
