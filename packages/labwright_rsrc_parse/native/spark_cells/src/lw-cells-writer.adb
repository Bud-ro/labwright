package body Lw.Cells.Writer is

   procedure Put_Bytes (Pool : Bytes; From : Offset; B : in out Bytes; At_Offset : Offset; Length : Offset) with
     Pre  => Octets.Fits (Pool, From, Length) and then Octets.Fits (B, At_Offset, Length),
     Post =>
       (for all J in At_Offset .. At_Offset + Length - 1 => B (J) = Pool (From + (J - At_Offset)))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Length);

   procedure Put_Leaf (S : Store; Pool : Bytes; I : Position; B : in out Bytes; At_Offset : Offset) with
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Kind_Of (S (I)) /= List
       and then Octets.Fits (B, At_Offset, Leaf_Size (S (I))),
     Post =>
       (for all J in At_Offset .. At_Offset + Leaf_Size (S (I)) - 1 =>
          B (J) = Leaf_Byte (S (I), Pool, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Leaf_Size (S (I)));

   procedure Put_Bytes (Pool : Bytes; From : Offset; B : in out Bytes; At_Offset : Offset; Length : Offset) is
   begin
      for T in 0 .. Length - 1 loop
         B (At_Offset + T) := Pool (From + T);
         pragma Loop_Invariant (for all J in At_Offset .. At_Offset + T => B (J) = Pool (From + (J - At_Offset)));
         pragma Loop_Invariant
           (for all J in B'Range => (if J < At_Offset or else J > At_Offset + T then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put_Bytes;

   procedure Put_Leaf (S : Store; Pool : Bytes; I : Position; B : in out Bytes; At_Offset : Offset) is
   begin
      case Kind_Of (S (I)) is
         when Int =>
            for T in 0 .. Width (Word_Of (S (I).Lead)) - 1 loop
               B (At_Offset + T) := Be_Byte (S (I).A, Word_Of (S (I).Lead), T);
               pragma Loop_Invariant
                 (for all J in At_Offset .. At_Offset + T =>
                    B (J) = Be_Byte (S (I).A, Word_Of (S (I).Lead), J - At_Offset));
               pragma Loop_Invariant
                 (for all J in B'Range => (if J < At_Offset or else J > At_Offset + T then B (J) = B'Loop_Entry (J)));
            end loop;
         when Text =>
            if Has_Pascal (S (I)) then
               B (At_Offset) := U8 (S (I).B);
               Put_Bytes (Pool, First (S (I)), B, At_Offset + 1, Count (S (I)));
            else
               Put_Bytes (Pool, First (S (I)), B, At_Offset, Count (S (I)));
            end if;
         when Opaque | Typed_Array =>
            Put_Bytes (Pool, First (S (I)), B, At_Offset, Count (S (I)));
         when List | Image | Block | Section | Unknown =>
            null;
      end case;
   end Put_Leaf;

   function Measure (S : Store; I : Position) return Offset is
      Total : Offset := 0;
   begin
      if Kind_Of (S (I)) /= List then
         Lemma_Leaf_Size (S, I);
         return Leaf_Size (S (I));
      end if;
      Lemma_Empty (S, I);
      for K in 0 .. Count (S (I)) - 1 loop
         Lemma_Step (S, I, K);
         Total := Sat (Total, Measure (S, Child (S, I, K)));
         pragma Loop_Invariant (Total = Prefix_Size (S, I, K + 1));
      end loop;
      return Total;
   end Measure;

   procedure Put (S : Store; Pool : Bytes; I : Position; B : in out Bytes; At_Offset : Offset) is
      Pos : Offset := At_Offset;
      Child_Size : Offset;
   begin
      if Kind_Of (S (I)) /= List then
         Lemma_Leaf_Size (S, I);
         Lemma_Leaf_Bytes (S, Pool, I);
         Put_Leaf (S, Pool, I, B, At_Offset);
         return;
      end if;
      Lemma_Empty (S, I);
      for K in 0 .. Count (S (I)) - 1 loop
         Lemma_Prefix_Below (S, I, K + 1);
         Lemma_Denote_Extends (S, Pool, I, K);
         Child_Size := Measure (S, Child (S, I, K));
         Put (S, Pool, Child (S, I, K), B, Pos);
         Pos := Pos + Child_Size;
         pragma Loop_Invariant (Prefix_Size (S, I, K + 1) <= Size (S, I));
         pragma Loop_Invariant (Pos = At_Offset + Prefix_Size (S, I, K + 1));
         pragma Loop_Invariant
           (for all J in At_Offset .. Pos - 1 => B (J) = Denote (S, Pool, I, K + 1, J - At_Offset));
         pragma Loop_Invariant
           (for all J in B'Range => (if J < At_Offset or else J >= Pos then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put;

   procedure Put_Word (B : in out Bytes; At_Offset : Offset; Value : U32) is
   begin
      for T in 0 .. Width (Be32_Word) - 1 loop
         B (At_Offset + T) := Be_Byte (Value, Be32_Word, T);
         pragma Loop_Invariant
           (for all J in At_Offset .. At_Offset + T => B (J) = Be_Byte (Value, Be32_Word, J - At_Offset));
         pragma Loop_Invariant
           (for all J in B'Range => (if J < At_Offset or else J > At_Offset + T then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put_Word;

   procedure Put_Zeros (B : in out Bytes; From : Offset; To : Offset) is
   begin
      for J in From .. To - 1 loop
         B (J) := 0;
         pragma Loop_Invariant (for all U in From .. J => B (U) = 0);
         pragma Loop_Invariant (for all U in B'Range => (if U < From or else U > J then B (U) = B'Loop_Entry (U)));
      end loop;
   end Put_Zeros;

end Lw.Cells.Writer;
