# Rules for SPARK work

1. Decide what you want to prove before writing the code. This is where involving the user is vital, as "what you want to prove" is basically "what you want to build". It also saves a great deal of time.
2. Aim for proofs to complete in a low number of reasoning steps, and be built out of small and modular pieces. Restructure for low reasoning steps where reasonable.
3. Escape hatches are illegal and linted for. Ex: No `pragma Assume` or turning off `SPARK_Mode`.
4. Proofs are slow, so ensure you set step limits and run sparingly.
5. Where that isn't possible, rely on cached proof results for speed of iteration.
6. Don't forget the power of non-formal methods. You can do a lot with a 9000+ file corpus before needing to prove things.
7. Prefer indices to pointers.
8. Prefer allowing client code to own the allocation strategy (such as by letting it supply the memory instead of allocating for it).
