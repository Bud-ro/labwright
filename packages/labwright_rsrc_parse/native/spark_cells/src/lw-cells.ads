with Lw.Octets;
with Lw.Records;

package Lw.Cells with
  Pure,
  Always_Terminates
is

   use Lw.Records;

   type Kind is
     (Opaque,
      Int,
      Text,
      List,
      Image,
      Block,
      Section,
      Typed_Array,
      Heap,
      Nest,
      Typed_List,
      Scalar,
      Counted,
      Counted_Text,
      Rect,
      Real,
      Ref,
      Open,
      Words,
      Item,
      Unknown);

   subtype Heap_Kind is Kind range Heap .. Item;

   subtype Record_Kind is Kind range Scalar .. Item;

   type Cell is record
      K    : U8;
      Lead : U8;
      Tag  : U16;
      A    : U32;
      B    : U32;
   end record;

   type Cell_Array is array (Position range <>) of Cell;

   subtype Store is Cell_Array with
     Predicate => Store'First = 0;

   type Word is (U8_Word, Be16_Word, Be32_Word);

   type Prefix is (No_Prefix, Pascal);

   type Byte_Order is (Big, Little);

   Max_Pascal : constant := Octets.Max_Pascal_Length;

   function Kind_Of (C : Cell) return Kind is
     (if C.K < Kind'Pos (Unknown) then Kind'Val (C.K) else Unknown);

   function Code (K : Kind) return U8 is (Kind'Pos (K));

   function Width (W : Word) return Offset is
     (case W is
        when U8_Word => 1,
        when Be16_Word => Octets.Be16_Size,
        when Be32_Word => Octets.Be32_Size);

   function Limit (W : Word) return U64 is (2 ** (U8_Bits * Natural (Width (W))));

   function Is_Word (Lead : U8) return Boolean is (Lead <= Word'Pos (Word'Last));

   function Word_Of (Lead : U8) return Word is (Word'Val (Lead)) with
     Pre => Is_Word (Lead);

   function Is_Prefix (Lead : U8) return Boolean is (Lead <= Prefix'Pos (Prefix'Last));

   function Has_Pascal (C : Cell) return Boolean is (C.Lead = Prefix'Pos (Pascal));

   function Be_Byte (Value : U32; W : Word; T : Offset) return U8 is
     (U8 (Shift_Right (Value, U8_Bits * Natural (Width (W) - 1 - T)) and U32 (U8'Last)))
   with Pre => T in 0 .. Width (W) - 1;

   function First (C : Cell) return Offset is (Offset (C.A));

   function Count (C : Cell) return Offset is (Offset (C.B));

   function Is_Parent (C : Cell) return Boolean is (Kind_Of (C) in List | Image | Section | Heap | Nest | Typed_List);

   function Is_Run (C : Cell) return Boolean is (Kind_Of (C) in List | Heap | Nest | Typed_List);

   function Has_Tail (C : Cell) return Boolean is (Kind_Of (C) = Nest and then C.Lead /= 0);

   Typed_Head : constant := List_Tag_At;

   function Head_Size (C : Cell) return Offset is
     (case Kind_Of (C) is
        when Heap => (if Stored_Length (C.Lead) then 0 else Length_Word),
        when Typed_List => Typed_Head,
        when others => 0);

   function Typed_Head_Byte (C : Cell; T : Offset) return U8 is
     (case T is
        when 0 => C.Lead,
        when 1 => Id_Of (C.Tag),
        when others => U8 (Count (C) mod (Max_Count + 1)))
   with Pre => T in 0 .. Typed_Head - 1;

   function Tail_Byte (C : Cell; T : Offset) return U8 is (if T = 0 then C.Lead else Id_Of (C.Tag)) with
     Pre => T in 0 .. Pair_Length - 1;

   function Heap_Sound (C : Cell; Pool : Bytes) return Boolean with Inline;

   function Record_Size (C : Cell) return Offset with Inline;

   function Record_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 with
     Inline,
     Pre  => Kind_Of (C) in Record_Kind and then Heap_Sound (C, Pool) and then T in 0 .. Record_Size (C) - 1;

   function Record_Head (C : Cell) return Offset with Inline;

   procedure Lemma_Record_Payload (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) in Record_Kind and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) <= Record_Size (C)
       and then (if Record_Head (C) < Record_Size (C) then First (C) + (Record_Size (C) - Record_Head (C)) <= Pool'Length)
       and then
         (for all T in Record_Head (C) .. Record_Size (C) - 1 =>
            Record_Byte (C, Pool, T) = Pool (First (C) + (T - Record_Head (C))));

   function Record_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean with
     Pre  => Kind_Of (C) in Record_Kind and then Octets.Fits (File, P, Len),
     Post =>
       Record_Matches'Result
       = (Heap_Sound (C, Pool)
          and then Record_Size (C) = Len
          and then (for all T in 0 .. Len - 1 => Record_Byte (C, Pool, T) = File (P + T)));

   procedure Put_Record (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) with
     Pre  => Kind_Of (C) in Record_Kind and then Heap_Sound (C, Pool) and then Octets.Fits (B, At_Offset, Record_Size (C)),
     Post =>
       (for all J in At_Offset .. At_Offset + Record_Size (C) - 1 => B (J) = Record_Byte (C, Pool, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Record_Size (C));

   function Linked (S : Store) return Boolean is
     (for all I in S'Range => (if Is_Parent (S (I)) then First (S (I)) + Count (S (I)) <= I));

   function Leaf_Sound (C : Cell; Pool : Bytes) return Boolean is
     (case Kind_Of (C) is
        when Opaque => First (C) + Count (C) <= Pool'Length,
        when Text =>
          First (C) + Count (C) <= Pool'Length
          and then Is_Prefix (C.Lead)
          and then (if Has_Pascal (C) then Count (C) <= Max_Pascal),
        when Int => Is_Word (C.Lead) and then C.B = 0 and then U64 (C.A) < Limit (Word_Of (C.Lead)),
        when Typed_Array =>
          First (C) + Count (C) <= Pool'Length
          and then C.Lead /= 0
          and then Count (C) mod Offset (C.Lead) = 0
          and then C.Tag <= Byte_Order'Pos (Byte_Order'Last),
        when Heap_Kind => Heap_Sound (C, Pool),
        when List | Image | Block | Section | Unknown => True);

   function Frame_Sound (S : Store; I : Position) return Boolean with
     Pre => I in S'Range;

   function Sound (S : Store; Pool : Bytes) return Boolean is
     (for all I in S'Range => Leaf_Sound (S (I), Pool) and then Frame_Sound (S, I));

   function Is_Sound (S : Store; Pool : Bytes) return Boolean with
     Post => Is_Sound'Result = Sound (S, Pool);

   function Child (S : Store; I : Position; K : Offset) return Position is (First (S (I)) + K) with
     Pre  => Linked (S) and then I in S'Range and then Is_Parent (S (I)) and then K in 0 .. Count (S (I)) - 1,
     Post => Child'Result < I;

   function Leaf_Size (C : Cell) return Offset is
     (case Kind_Of (C) is
        when Opaque | Typed_Array => Count (C),
        when Text => Count (C) + (if Has_Pascal (C) then 1 else 0),
        when Int => (if Is_Word (C.Lead) then Width (Word_Of (C.Lead)) else 0),
        when Record_Kind => Record_Size (C),
        when List | Image | Block | Section | Heap | Nest | Typed_List | Unknown => 0);

   function Arity (C : Cell) return Offset is
     (if Is_Run (C) then Count (C) + (if Has_Tail (C) then 1 else 0) else 0);

   function Sat (X : Offset; Y : Offset) return Offset is (if X <= Max_Offset - Y then X + Y else Max_Offset);

   function Prefix_Size (S : Store; I : Position; K : Offset) return Offset with
     Ghost,
     Pre                => Linked (S) and then I in S'Range and then K in 0 .. Arity (S (I)),
     Subprogram_Variant => (Decreases => I, Decreases => K);

   function Size (S : Store; I : Position) return Offset is (Prefix_Size (S, I, Arity (S (I)))) with
     Ghost,
     Pre => Linked (S) and then I in S'Range;

   function Heap_Word (S : Store; I : Position) return U32 is
     (U32 ((if Size (S, I) >= Length_Word then Size (S, I) - Length_Word else 0) mod 2 ** 32))
   with Ghost, Pre => Linked (S) and then I in S'Range;

   function Head_Byte (S : Store; I : Position; T : Offset) return U8 is
     (if Kind_Of (S (I)) = Heap then Be_Byte (Heap_Word (S, I), Be32_Word, T) else Typed_Head_Byte (S (I), T))
   with
     Ghost,
     Pre =>
       Linked (S)
       and then I in S'Range
       and then Kind_Of (S (I)) in Heap | Typed_List
       and then T in 0 .. Head_Size (S (I)) - 1;

   function Leaf_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 is
     (case Kind_Of (C) is
        when Int => Be_Byte (C.A, Word_Of (C.Lead), T),
        when Text =>
          (if not Has_Pascal (C) then Pool (First (C) + T) elsif T = 0 then U8 (C.B) else Pool (First (C) + T - 1)),
        when Record_Kind => Record_Byte (C, Pool, T),
        when Opaque | Typed_Array | List | Image | Block | Section | Heap | Nest | Typed_List | Unknown =>
          Pool (First (C) + T))
   with Pre => Leaf_Sound (C, Pool) and then not Is_Run (C) and then T in 0 .. Leaf_Size (C) - 1;

   function Denote (S : Store; Pool : Bytes; I : Position; K : Offset; T : Offset) return U8 with
     Ghost,
     Pre                =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then K in 0 .. Arity (S (I))
       and then Prefix_Size (S, I, K) < Max_Offset
       and then T in 0 .. Prefix_Size (S, I, K) - 1,
     Subprogram_Variant => (Decreases => I, Decreases => K);

   function Encodes (S : Store; Pool : Bytes; I : Position; B : Bytes; At_Offset : Offset) return Boolean is
     (Size (S, I) < Max_Offset
      and then Octets.Fits (B, At_Offset, Size (S, I))
      and then
        (for all J in At_Offset .. At_Offset + Size (S, I) - 1 =>
           B (J) = Denote (S, Pool, I, Arity (S (I)), J - At_Offset)))
   with
     Ghost,
     Pre => Linked (S) and then Sound (S, Pool) and then I in S'Range;

   function Agree (X : Bytes; Y : Bytes; From : Offset; To : Offset) return Boolean is
     (for all J in From .. To - 1 => X (J) = Y (J))
   with
     Ghost,
     Pre => To <= X'Length and then To <= Y'Length;

   function Word_Image (Value : U32; B : Bytes; At_Offset : Offset) return Boolean is
     (for all J in At_Offset .. At_Offset + Width (Be32_Word) - 1 =>
        B (J) = Be_Byte (Value, Be32_Word, J - At_Offset))
   with
     Ghost,
     Pre => Octets.Fits (B, At_Offset, Width (Be32_Word));

   function Zeros (B : Bytes; From : Offset; To : Offset) return Boolean is
     (for all J in From .. To - 1 => B (J) = 0)
   with
     Ghost,
     Pre => To <= B'Length;

   procedure Lemma_Leaf_Size (S : Store; I : Position) with
     Ghost,
     Pre  => Linked (S) and then I in S'Range and then not Is_Run (S (I)),
     Post => Size (S, I) = Leaf_Size (S (I));

   procedure Lemma_Leaf_Bytes (S : Store; Pool : Bytes; I : Position) with
     Ghost,
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then not Is_Run (S (I))
       and then Size (S, I) = Leaf_Size (S (I))
       and then Leaf_Size (S (I)) < Max_Offset,
     Post => (for all T in 0 .. Leaf_Size (S (I)) - 1 => Denote (S, Pool, I, 0, T) = Leaf_Byte (S (I), Pool, T));

   procedure Lemma_Head (S : Store; I : Position) with
     Ghost,
     Pre  => Linked (S) and then I in S'Range and then Is_Run (S (I)),
     Post => Prefix_Size (S, I, 0) = Head_Size (S (I));

   procedure Lemma_Head_Bytes (S : Store; Pool : Bytes; I : Position) with
     Ghost,
     Pre  => Linked (S) and then Sound (S, Pool) and then I in S'Range and then Kind_Of (S (I)) in Heap | Typed_List,
     Post => (for all T in 0 .. Head_Size (S (I)) - 1 => Denote (S, Pool, I, 0, T) = Head_Byte (S, I, T));

   procedure Lemma_Step (S : Store; I : Position; K : Offset) with
     Ghost,
     Pre  => Linked (S) and then I in S'Range and then Is_Run (S (I)) and then K in 0 .. Count (S (I)) - 1,
     Post => Prefix_Size (S, I, K + 1) = Sat (Prefix_Size (S, I, K), Size (S, Child (S, I, K)));

   procedure Lemma_Tail_Step (S : Store; I : Position) with
     Ghost,
     Pre  => Linked (S) and then I in S'Range and then Has_Tail (S (I)),
     Post => Prefix_Size (S, I, Count (S (I)) + 1) = Sat (Prefix_Size (S, I, Count (S (I))), Pair_Length);

   procedure Lemma_Prefix_Below (S : Store; I : Position; K : Offset) with
     Ghost,
     Pre  => Linked (S) and then I in S'Range and then K in 0 .. Arity (S (I)),
     Post => Prefix_Size (S, I, K) <= Size (S, I);

   procedure Lemma_Denote_Extends (S : Store; Pool : Bytes; I : Position; K : Offset) with
     Ghost,
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Is_Run (S (I))
       and then K in 0 .. Count (S (I)) - 1
       and then Prefix_Size (S, I, K + 1) < Max_Offset,
     Post =>
       Prefix_Size (S, I, K + 1) = Prefix_Size (S, I, K) + Size (S, Child (S, I, K))
       and then
         (for all T in 0 .. Prefix_Size (S, I, K) - 1 => Denote (S, Pool, I, K + 1, T) = Denote (S, Pool, I, K, T))
       and then
         (for all T in Prefix_Size (S, I, K) .. Prefix_Size (S, I, K + 1) - 1 =>
            Denote (S, Pool, I, K + 1, T)
            = Denote (S, Pool, Child (S, I, K), Arity (S (Child (S, I, K))), T - Prefix_Size (S, I, K)));

   procedure Lemma_Head_Kept (S : Store; Pool : Bytes; I : Position; K : Offset) with
     Ghost,
     Pre                =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Is_Run (S (I))
       and then K in 0 .. Arity (S (I))
       and then Prefix_Size (S, I, K) < Max_Offset,
     Post               =>
       Head_Size (S (I)) <= Prefix_Size (S, I, K)
       and then (for all T in 0 .. Head_Size (S (I)) - 1 => Denote (S, Pool, I, K, T) = Denote (S, Pool, I, 0, T)),
     Subprogram_Variant => (Decreases => K);

   procedure Lemma_Denote_Tail (S : Store; Pool : Bytes; I : Position) with
     Ghost,
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Has_Tail (S (I))
       and then Prefix_Size (S, I, Count (S (I)) + 1) < Max_Offset,
     Post =>
       Prefix_Size (S, I, Count (S (I)) + 1) = Prefix_Size (S, I, Count (S (I))) + Pair_Length
       and then
         (for all T in 0 .. Prefix_Size (S, I, Count (S (I))) - 1 =>
            Denote (S, Pool, I, Count (S (I)) + 1, T) = Denote (S, Pool, I, Count (S (I)), T))
       and then
         (for all T in Prefix_Size (S, I, Count (S (I))) .. Prefix_Size (S, I, Count (S (I)) + 1) - 1 =>
            Denote (S, Pool, I, Count (S (I)) + 1, T) = Tail_Byte (S (I), T - Prefix_Size (S, I, Count (S (I)))));

   procedure Lemma_Encodes_Unique (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   with
     Ghost,
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Encodes (S, Pool, I, X, At_Offset)
       and then Encodes (S, Pool, I, Y, At_Offset),
     Post => Agree (X, Y, At_Offset, At_Offset + Size (S, I));

   procedure Lemma_Agree_Join (X : Bytes; Y : Bytes; From : Offset; Mid : Offset; To : Offset) with
     Ghost,
     Pre  =>
       From <= Mid
       and then Mid <= To
       and then To <= X'Length
       and then To <= Y'Length
       and then Agree (X, Y, From, Mid)
       and then Agree (X, Y, Mid, To),
     Post => Agree (X, Y, From, To);

   procedure Lemma_Encodes_Frame (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   with
     Ghost,
     Pre  =>
       Linked (S)
       and then Sound (S, Pool)
       and then I in S'Range
       and then Encodes (S, Pool, I, X, At_Offset)
       and then X'Length = Y'Length
       and then Agree (X, Y, At_Offset, At_Offset + Size (S, I)),
     Post => Encodes (S, Pool, I, Y, At_Offset);

end Lw.Cells;
