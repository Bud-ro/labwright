package body Lw.Cells is

   function Prefix_Size (S : Store; I : Position; K : Offset) return Offset is
     (if Kind_Of (S (I)) /= List then Leaf_Size (S (I))
      elsif K = 0 then 0
      else Sat (Prefix_Size (S, I, K - 1), Prefix_Size (S, Child (S, I, K - 1), Arity (S (Child (S, I, K - 1))))));

   function Denote (S : Store; Pool : Bytes; I : Position; K : Offset; T : Offset) return U8 is
     (if Kind_Of (S (I)) /= List then Leaf_Byte (S (I), Pool, T)
      elsif T < Prefix_Size (S, I, K - 1) then Denote (S, Pool, I, K - 1, T)
      else Denote (S, Pool, Child (S, I, K - 1), Arity (S (Child (S, I, K - 1))), T - Prefix_Size (S, I, K - 1)));

   procedure Lemma_Leaf_Size (S : Store; I : Position) is null;

   procedure Lemma_Leaf_Bytes (S : Store; Pool : Bytes; I : Position) is null;

   procedure Lemma_Empty (S : Store; I : Position) is null;

   procedure Lemma_Step (S : Store; I : Position; K : Offset) is null;

   procedure Lemma_Denote_Extends (S : Store; Pool : Bytes; I : Position; K : Offset) is null;

   procedure Lemma_Prefix_Below (S : Store; I : Position; K : Offset) is
   begin
      for J in K .. Arity (S (I)) - 1 loop
         Lemma_Step (S, I, J);
         pragma Loop_Invariant (Prefix_Size (S, I, K) <= Prefix_Size (S, I, J + 1));
      end loop;
   end Lemma_Prefix_Below;

   procedure Lemma_Encodes_Unique (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   is null;

   procedure Lemma_Agree_Join (X : Bytes; Y : Bytes; From : Offset; Mid : Offset; To : Offset) is null;

   procedure Lemma_Encodes_Frame (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   is null;

end Lw.Cells;
