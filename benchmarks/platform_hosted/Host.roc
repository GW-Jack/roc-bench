## Hosted functions exercising scalar, record, and owned-Str ABI boundaries.
Host := [].{
    mix_u64! : U64, U64 => U64
    step_rec! : { a : U64, b : U64, c : U64, d : U64 } => { a : U64, b : U64, c : U64, d : U64 }
    hash_str! : Str, U64 => U64
}
