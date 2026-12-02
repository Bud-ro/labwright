package body Lw.Cells is

   Word_Bits : constant := 32;

   function Value_Of (C : Cell) return U64 is (Shift_Left (U64 (C.B), Word_Bits) or U64 (C.A));

   function Scalar_Width (C : Cell) return Offset is (Offset'Max (0, Width_Of (C.Lead)));

   function Alternate_Form (C : Cell) return Boolean is (Has (C.Tag, Alternate));

   function Payload_Length (C : Cell) return Offset is (if Kind_Of (C) in Rect | Real then Rect_Length else Count (C));

   function Escaped (C : Cell) return Boolean is
     (Escapes (C.Lead) and then (Alternate_Form (C) or else Payload_Length (C) >= Escaped_Length));

   function Length_Size (C : Cell) return Offset is (if Escaped (C) then Escaped_Head - Pair_Length else 1);

   function Narrow (V : U32; Alt : Boolean) return Boolean is (not Alt and then V < Narrow_Limit);

   function Oid_Size (V : U32; Alt : Boolean) return Offset is (if Narrow (V, Alt) then Narrow_Oid else Wide_Oid);

   function Elements (C : Cell) return Offset is (Count (C) / Element_Size);

   function Item_Tag (C : Cell) return U8 is (if Has (C.Tag, Oid_Items) then Oid_Tag else Long_Tag);

   function Length_Sound (C : Cell) return Boolean is
     ((if Alternate_Form (C) then Escapes (C.Lead) and then Payload_Length (C) < Escaped_Length)
      and then
        (if Escaped (C) then Payload_Length (C) <= Max_Escaped else Payload_Length (C) <= Escaped_Length));

   function Heap_Sound (C : Cell; Pool : Bytes) return Boolean is
     (case Kind_Of (C) is
        when Nest => C.Lead = 0 or else Is_Close (C.Lead),
        when Typed_List => Count (C) <= Max_Count and then not Has (C.Tag, Short),
        when Scalar =>
          Width_Of (C.Lead) /= No_Width and then Value_Of (C) < 2 ** Natural (U8_Bits * Width_Of (C.Lead)),
        when Counted | Counted_Text => First (C) + Count (C) <= Pool'Length and then Length_Sound (C),
        when Rect | Real => Length_Sound (C),
        when Ref => Narrow (C.A, False) or else not Alternate_Form (C),
        when Open => C.A <= Max_Class and then (Narrow (C.B, False) or else not Alternate_Form (C)),
        when Words =>
          First (C) + Count (C) <= Pool'Length
          and then Width_Field (C.Tag) = Two
          and then not Little_Order (C.Tag)
          and then Count (C) mod Element_Size = 0
          and then Elements (C) <= Max_Count
          and then not (Has (C.Tag, Short) and then Has (C.Tag, Oid_Items))
          and then
            (if Has (C.Tag, Oid_Items)
             then (for all E in 0 .. Elements (C) - 1 => (Pool (First (C) + Element_Size * E) and Wide_Bit) = 0)),
        when Item =>
          (if C.Lead = Oid_Tag then Narrow (C.A, False) or else not Alternate_Form (C)
           else C.A <= Max_Class and then not Alternate_Form (C)),
        when others => True);

   function Has_First (S : Store; C : Cell) return Boolean is (Count (C) >= 1 and then First (C) < S'Length);

   function Frame_Sound (S : Store; I : Position) return Boolean is
     (case Kind_Of (S (I)) is
        when Heap =>
          (if Stored_Length (S (I).Lead)
           then
             Has_First (S, S (I))
             and then Kind_Of (S (First (S (I)))) = Int
             and then S (First (S (I))).Lead = Word'Pos (Be32_Word)),
        when Nest => Has_First (S, S (I)) and then Is_Open (S (First (S (I))).Lead),
        when Typed_List =>
          First (S (I)) + Count (S (I)) <= S'Length
          and then (for all K in First (S (I)) .. First (S (I)) + Count (S (I)) - 1 => Kind_Of (S (K)) = Item),
        when others => True);

   function Record_Size (C : Cell) return Offset is
     (case Kind_Of (C) is
        when Scalar => Pair_Length + Scalar_Width (C),
        when Counted | Counted_Text | Rect | Real => Pair_Length + Length_Size (C) + Payload_Length (C),
        when Ref => List_Head + Oid_Size (C.A, Alternate_Form (C)),
        when Open => Open_Oid_At + Oid_Size (C.B, Alternate_Form (C)),
        when Words => Typed_Head + (if Has (C.Tag, Short) then 1 + Count (C) else Long_Element * Elements (C)),
        when Item => 1 + (if C.Lead = Oid_Tag then Oid_Size (C.A, Alternate_Form (C)) else Element_Size),
        when others => 0);

   function Pair_Byte (C : Cell; T : Offset) return U8 is (if T = 0 then C.Lead else Id_Of (C.Tag)) with
     Pre => T in 0 .. Pair_Length - 1;

   function Value_Byte (C : Cell; T : Offset) return U8 is
     (U8 (Shift_Right (Value_Of (C), U8_Bits * Natural (Scalar_Width (C) - 1 - T)) and U64 (U8'Last)))
   with Pre => T in 0 .. Scalar_Width (C) - 1;

   function Oid_Byte (V : U32; Alt : Boolean; T : Offset) return U8 is
     (if Narrow (V, Alt) then Be_Byte (V, Be16_Word, T)
      elsif T = 0 then Wide_Escape
      elsif T = 1 then 0
      else Be_Byte (V, Be32_Word, T - Wide_Value_At))
   with Pre => T in 0 .. Oid_Size (V, Alt) - 1;

   function Counted_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 is
     (if T < Pair_Length then Pair_Byte (C, T)
      elsif T < Pair_Length + Length_Size (C)
      then
        (if not Escaped (C) then U8 (Payload_Length (C) mod 2 ** U8_Bits)
         elsif T = Pair_Length then Escaped_Length
         elsif T = Pair_Length + 1 then U8 (Payload_Length (C) / 2 ** U8_Bits mod 2 ** U8_Bits)
         else U8 (Payload_Length (C) mod 2 ** U8_Bits))
      elsif Kind_Of (C) in Rect | Real
      then
        (if T - Pair_Length - Length_Size (C) < Rect_Half
         then Be_Byte (C.A, Be32_Word, T - Pair_Length - Length_Size (C))
         else Be_Byte (C.B, Be32_Word, T - Pair_Length - Length_Size (C) - Rect_Half))
      else Pool (First (C) + T - Pair_Length - Length_Size (C)))
   with
     Pre =>
       Kind_Of (C) in Counted | Counted_Text | Rect | Real
       and then (if Kind_Of (C) in Counted | Counted_Text then First (C) + Count (C) <= Pool'Length)
       and then T in 0 .. Pair_Length + Length_Size (C) + Payload_Length (C) - 1;

   function Ref_Byte (C : Cell; T : Offset) return U8 is
     (if T < Pair_Length then Pair_Byte (C, T)
      elsif T = Count_At then Ref_Items
      elsif T = List_Tag_At then Oid_Tag
      else Oid_Byte (C.A, Alternate_Form (C), T - List_Head))
   with Pre => T in 0 .. List_Head + Oid_Size (C.A, Alternate_Form (C)) - 1;

   function Open_Byte (C : Cell; T : Offset) return U8 is
     (if T < Pair_Length then Pair_Byte (C, T)
      elsif T = Count_At then Open_Items
      elsif T = List_Tag_At then Long_Tag
      elsif T < List_Head + Class_Size then Be_Byte (C.A, Be16_Word, T - List_Head)
      elsif T = List_Head + Class_Size then Oid_Tag
      else Oid_Byte (C.B, Alternate_Form (C), T - Open_Oid_At))
   with Pre => T in 0 .. Open_Oid_At + Oid_Size (C.B, Alternate_Form (C)) - 1;

   function Words_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 is
     (if T < Pair_Length then Pair_Byte (C, T)
      elsif T = Count_At then U8 (Elements (C) mod 2 ** U8_Bits)
      elsif Has (C.Tag, Short) then (if T = Typed_Head then Short_Tag else Pool (First (C) + T - Typed_Head - 1))
      elsif (T - Typed_Head) mod Long_Element = 0 then Item_Tag (C)
      else Pool (First (C) + Element_Size * ((T - Typed_Head) / Long_Element) + (T - Typed_Head) mod Long_Element - 1))
   with
     Pre =>
       Kind_Of (C) = Words
       and then First (C) + Count (C) <= Pool'Length
       and then Count (C) mod Element_Size = 0
       and then T in 0 .. Typed_Head + (if Has (C.Tag, Short) then 1 + Count (C) else Long_Element * Elements (C)) - 1;

   function Item_Byte (C : Cell; T : Offset) return U8 is
     (if T = 0 then C.Lead
      elsif C.Lead = Oid_Tag then Oid_Byte (C.A, Alternate_Form (C), T - 1)
      else Be_Byte (C.A, Be16_Word, T - 1))
   with Pre => T in 0 .. (if C.Lead = Oid_Tag then Oid_Size (C.A, Alternate_Form (C)) else Element_Size);

   function Record_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 is
     (case Kind_Of (C) is
        when Scalar => (if T < Pair_Length then Pair_Byte (C, T) else Value_Byte (C, T - Pair_Length)),
        when Counted | Counted_Text | Rect | Real => Counted_Byte (C, Pool, T),
        when Ref => Ref_Byte (C, T),
        when Open => Open_Byte (C, T),
        when Words => Words_Byte (C, Pool, T),
        when others => Item_Byte (C, T));

   function Prefix_Size (S : Store; I : Position; K : Offset) return Offset is
     (if not Is_Run (S (I)) then Leaf_Size (S (I))
      elsif K = 0 then Head_Size (S (I))
      elsif K <= Count (S (I))
      then Sat (Prefix_Size (S, I, K - 1), Prefix_Size (S, Child (S, I, K - 1), Arity (S (Child (S, I, K - 1)))))
      else Sat (Prefix_Size (S, I, K - 1), Pair_Length));

   function Denote (S : Store; Pool : Bytes; I : Position; K : Offset; T : Offset) return U8 is
     (if not Is_Run (S (I)) then Leaf_Byte (S (I), Pool, T)
      elsif K = 0 then Head_Byte (S, I, T)
      elsif T < Prefix_Size (S, I, K - 1) then Denote (S, Pool, I, K - 1, T)
      elsif K <= Count (S (I))
      then Denote (S, Pool, Child (S, I, K - 1), Arity (S (Child (S, I, K - 1))), T - Prefix_Size (S, I, K - 1))
      else Tail_Byte (S (I), T - Prefix_Size (S, I, K - 1)));

   procedure Lemma_Leaf_Size (S : Store; I : Position) is null;

   procedure Lemma_Leaf_Bytes (S : Store; Pool : Bytes; I : Position) is null;

   procedure Lemma_Head (S : Store; I : Position) is null;

   procedure Lemma_Head_Bytes (S : Store; Pool : Bytes; I : Position) is null;

   procedure Lemma_Step (S : Store; I : Position; K : Offset) is null;

   procedure Lemma_Tail_Step (S : Store; I : Position) is null;

   procedure Lemma_Denote_Extends (S : Store; Pool : Bytes; I : Position; K : Offset) is null;

   procedure Lemma_Denote_Tail (S : Store; Pool : Bytes; I : Position) is null;

   procedure Lemma_Prefix_Below (S : Store; I : Position; K : Offset) is
   begin
      for J in K .. Arity (S (I)) - 1 loop
         if J < Count (S (I)) then
            Lemma_Step (S, I, J);
         else
            Lemma_Tail_Step (S, I);
         end if;
         pragma Loop_Invariant (Prefix_Size (S, I, K) <= Prefix_Size (S, I, J + 1));
      end loop;
   end Lemma_Prefix_Below;

   procedure Lemma_Encodes_Unique (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   is null;

   procedure Lemma_Agree_Join (X : Bytes; Y : Bytes; From : Offset; Mid : Offset; To : Offset) is null;

   procedure Lemma_Encodes_Frame (S : Store; Pool : Bytes; I : Position; X : Bytes; Y : Bytes; At_Offset : Offset)
   is null;

end Lw.Cells;
