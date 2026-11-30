package Lw.Keyed with
  Pure,
  Always_Terminates
is

   type Pair is record
      Key   : U32;
      Value : U32;
   end record;

   type Pair_Array is array (Position range <>) of Pair;

   subtype Pairs is Pair_Array with
     Predicate => Pairs'First = 0;

   procedure Sort (Items : in out Pairs);

   function Lower_Bound (Items : Pairs; Key : U32) return Offset with
     Post => Lower_Bound'Result <= Items'Length;

end Lw.Keyed;
