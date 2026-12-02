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

   function Is_Sound (S : Store; Pool : Bytes) return Boolean is
   begin
      for I in S'Range loop
         if not (Leaf_Sound (S (I), Pool) and then Frame_Sound (S, I)) then
            return False;
         end if;
         pragma Loop_Invariant (for all J in S'First .. I => Leaf_Sound (S (J), Pool) and then Frame_Sound (S, J));
      end loop;
      return True;
   end Is_Sound;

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

   function Counted_Fixed_Byte (C : Cell; T : Offset) return U8 is
     (if T < Pair_Length then Pair_Byte (C, T)
      elsif T < Pair_Length + Length_Size (C)
      then
        (if not Escaped (C) then U8 (Payload_Length (C) mod 2 ** U8_Bits)
         elsif T = Pair_Length then Escaped_Length
         elsif T = Pair_Length + 1 then U8 (Payload_Length (C) / 2 ** U8_Bits mod 2 ** U8_Bits)
         else U8 (Payload_Length (C) mod 2 ** U8_Bits))
      elsif T - Pair_Length - Length_Size (C) < Rect_Half
      then Be_Byte (C.A, Be32_Word, T - Pair_Length - Length_Size (C))
      else Be_Byte (C.B, Be32_Word, T - Pair_Length - Length_Size (C) - Rect_Half))
   with Pre => T in 0 .. Pair_Length + Length_Size (C) + Rect_Length - 1;

   function Counted_Byte (C : Cell; Pool : Bytes; T : Offset) return U8 is
     (if T < Pair_Length + Length_Size (C) or else Kind_Of (C) in Rect | Real then Counted_Fixed_Byte (C, T)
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

   function Record_Head (C : Cell) return Offset is
     (case Kind_Of (C) is
        when Counted | Counted_Text => Pair_Length + Length_Size (C),
        when Words => (if Has (C.Tag, Short) then Typed_Head + 1 else Record_Size (C)),
        when others => Record_Size (C));

   procedure Lemma_Record_Payload (C : Cell; Pool : Bytes) is null;

   Max_Head : constant := 16;

   function Record_Image (C : Cell; Pool : Bytes; B : Bytes; At_Offset : Offset; Upto : Offset) return Boolean is
     (for all J in At_Offset .. At_Offset + Upto - 1 => B (J) = Record_Byte (C, Pool, J - At_Offset))
   with
     Ghost,
     Pre =>
       Kind_Of (C) in Record_Kind
       and then Heap_Sound (C, Pool)
       and then Upto <= Record_Size (C)
       and then Octets.Fits (B, At_Offset, Upto);

   procedure Lemma_Scalar_Bytes (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) = Scalar and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) = Pair_Length + Scalar_Width (C)
       and then (for all T in Offset range 0 .. Pair_Length - 1 => Record_Byte (C, Pool, T) = Pair_Byte (C, T))
       and then
         (for all T in Pair_Length .. Record_Head (C) - 1 =>
            Record_Byte (C, Pool, T) = Value_Byte (C, T - Pair_Length));

   procedure Lemma_Counted_Bytes (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) in Counted | Counted_Text | Rect | Real and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) = Pair_Length + Length_Size (C) + (if Kind_Of (C) in Rect | Real then Rect_Length else 0)
       and then (for all T in 0 .. Record_Head (C) - 1 => Record_Byte (C, Pool, T) = Counted_Fixed_Byte (C, T));

   procedure Lemma_Ref_Bytes (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) = Ref and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) = List_Head + Oid_Size (C.A, Alternate_Form (C))
       and then (for all T in 0 .. Record_Head (C) - 1 => Record_Byte (C, Pool, T) = Ref_Byte (C, T));

   procedure Lemma_Open_Bytes (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) = Open and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) = Open_Oid_At + Oid_Size (C.B, Alternate_Form (C))
       and then (for all T in 0 .. Record_Head (C) - 1 => Record_Byte (C, Pool, T) = Open_Byte (C, T));

   procedure Lemma_Item_Bytes (C : Cell; Pool : Bytes) with
     Ghost,
     Pre  => Kind_Of (C) = Item and then Heap_Sound (C, Pool),
     Post =>
       Record_Head (C) = Record_Size (C)
       and then (for all T in 0 .. Record_Head (C) - 1 => Record_Byte (C, Pool, T) = Item_Byte (C, T));

   procedure Lemma_Long_Words (C : Cell; Pool : Bytes; E : Offset) with
     Ghost,
     Pre  =>
       Kind_Of (C) = Words and then Heap_Sound (C, Pool) and then not Has (C.Tag, Short) and then E in 0 .. Elements (C) - 1,
     Post =>
       Record_Byte (C, Pool, Typed_Head + Long_Element * E) = Item_Tag (C)
       and then Record_Byte (C, Pool, Typed_Head + Long_Element * E + 1) = Pool (First (C) + Element_Size * E)
       and then Record_Byte (C, Pool, Typed_Head + Long_Element * E + 2) = Pool (First (C) + Element_Size * E + 1);

   procedure Lemma_Scalar_Bytes (C : Cell; Pool : Bytes) is null;
   procedure Lemma_Counted_Bytes (C : Cell; Pool : Bytes) is null;
   procedure Lemma_Ref_Bytes (C : Cell; Pool : Bytes) is null;
   procedure Lemma_Open_Bytes (C : Cell; Pool : Bytes) is null;
   procedure Lemma_Item_Bytes (C : Cell; Pool : Bytes) is null;

   procedure Lemma_Long_Words (C : Cell; Pool : Bytes; E : Offset) is null;

   procedure Put_Pair (C : Cell; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, Pair_Length),
     Post =>
       (for all J in At_Offset .. At_Offset + Pair_Length - 1 => B (J) = Pair_Byte (C, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Pair_Length);

   procedure Put_Oid (V : U32; Alt : Boolean; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, Oid_Size (V, Alt)),
     Post =>
       (for all J in At_Offset .. At_Offset + Oid_Size (V, Alt) - 1 => B (J) = Oid_Byte (V, Alt, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Oid_Size (V, Alt));

   procedure Put_Counted_Head (C : Cell; B : in out Bytes; At_Offset : Offset; Head : Offset) with
     Pre  =>
       Head = Pair_Length + Length_Size (C) + (if Kind_Of (C) in Rect | Real then Rect_Length else 0)
       and then Octets.Fits (B, At_Offset, Head),
     Post =>
       (for all J in At_Offset .. At_Offset + Head - 1 => B (J) = Counted_Fixed_Byte (C, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Head);

   procedure Put_Ref_Head (C : Cell; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, List_Head + Oid_Size (C.A, Alternate_Form (C))),
     Post =>
       (for all J in At_Offset .. At_Offset + List_Head + Oid_Size (C.A, Alternate_Form (C)) - 1 =>
          B (J) = Ref_Byte (C, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, List_Head + Oid_Size (C.A, Alternate_Form (C)));

   procedure Put_Open_Head (C : Cell; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, Open_Oid_At + Oid_Size (C.B, Alternate_Form (C))),
     Post =>
       (for all J in At_Offset .. At_Offset + Open_Oid_At + Oid_Size (C.B, Alternate_Form (C)) - 1 =>
          B (J) = Open_Byte (C, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Open_Oid_At + Oid_Size (C.B, Alternate_Form (C)));

   procedure Put_Item_Head (C : Cell; B : in out Bytes; At_Offset : Offset) with
     Pre  => Kind_Of (C) = Item and then Octets.Fits (B, At_Offset, Record_Size (C)),
     Post =>
       (for all J in At_Offset .. At_Offset + Record_Size (C) - 1 => B (J) = Item_Byte (C, J - At_Offset))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Record_Size (C));

   procedure Put_Scalar_Head (C : Cell; B : in out Bytes; At_Offset : Offset) with
     Pre  => Octets.Fits (B, At_Offset, Pair_Length + Scalar_Width (C)),
     Post =>
       (for all J in At_Offset .. At_Offset + Pair_Length - 1 => B (J) = Pair_Byte (C, J - At_Offset))
       and then
         (for all J in At_Offset + Pair_Length .. At_Offset + Pair_Length + Scalar_Width (C) - 1 =>
            B (J) = Value_Byte (C, J - At_Offset - Pair_Length))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Pair_Length + Scalar_Width (C));

   procedure Put_Words_Head (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) with
     Pre  => Kind_Of (C) = Words and then Heap_Sound (C, Pool) and then Octets.Fits (B, At_Offset, Record_Head (C)),
     Post =>
       Record_Head (C) <= Record_Size (C)
       and then Record_Image (C, Pool, B, At_Offset, Record_Head (C))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Record_Head (C));

   procedure Put_Record_Head (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) with
     Pre  =>
       Kind_Of (C) in Record_Kind and then Heap_Sound (C, Pool) and then Octets.Fits (B, At_Offset, Record_Head (C)),
     Post =>
       Record_Head (C) <= Record_Size (C)
       and then Record_Image (C, Pool, B, At_Offset, Record_Head (C))
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Record_Head (C));

   function Head_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Head : Offset) return Boolean with
     Pre  =>
       Kind_Of (C) in Record_Kind
       and then Heap_Sound (C, Pool)
       and then Head <= Record_Size (C)
       and then Octets.Fits (File, P, Head),
     Post => Head_Matches'Result = (for all T in 0 .. Head - 1 => Record_Byte (C, Pool, T) = File (P + T));

   function Bytes_Match (Pool : Bytes; From : Offset; File : Bytes; P : Offset; Length : Offset) return Boolean with
     Pre  => Octets.Fits (Pool, From, Length) and then Octets.Fits (File, P, Length),
     Post => Bytes_Match'Result = (for all T in 0 .. Length - 1 => Pool (From + T) = File (P + T));

   function Tail_Matches (Pool : Bytes; From : Offset; File : Bytes; P : Offset; Head : Offset; Len : Offset)
     return Boolean
   with
     Pre  => Head <= Len and then Octets.Fits (Pool, From, Len - Head) and then Octets.Fits (File, P, Len),
     Post => Tail_Matches'Result = (for all T in Head .. Len - 1 => Pool (From + (T - Head)) = File (P + T));

   function Tail_Matches (Pool : Bytes; From : Offset; File : Bytes; P : Offset; Head : Offset; Len : Offset)
     return Boolean is
   begin
      for T in Head .. Len - 1 loop
         if Pool (From + (T - Head)) /= File (P + T) then
            return False;
         end if;
         pragma Loop_Invariant (for all U in Head .. T => Pool (From + (U - Head)) = File (P + U));
      end loop;
      return True;
   end Tail_Matches;

   procedure Put_Pair (C : Cell; B : in out Bytes; At_Offset : Offset) is
   begin
      B (At_Offset) := C.Lead;
      B (At_Offset + 1) := Id_Of (C.Tag);
   end Put_Pair;

   procedure Put_Oid (V : U32; Alt : Boolean; B : in out Bytes; At_Offset : Offset) is
   begin
      if Narrow (V, Alt) then
         B (At_Offset) := Be_Byte (V, Be16_Word, 0);
         B (At_Offset + 1) := Be_Byte (V, Be16_Word, 1);
      else
         B (At_Offset) := Wide_Escape;
         B (At_Offset + 1) := 0;
         B (At_Offset + 2) := Be_Byte (V, Be32_Word, 0);
         B (At_Offset + 3) := Be_Byte (V, Be32_Word, 1);
         B (At_Offset + 4) := Be_Byte (V, Be32_Word, 2);
         B (At_Offset + 5) := Be_Byte (V, Be32_Word, 3);
      end if;
   end Put_Oid;

   procedure Put_Counted_Head (C : Cell; B : in out Bytes; At_Offset : Offset; Head : Offset) is
      Length_At : constant Offset := At_Offset + Pair_Length;
      Body_At : constant Offset := Length_At + Length_Size (C);
   begin
      Put_Pair (C, B, At_Offset);
      if Escaped (C) then
         B (Length_At) := Escaped_Length;
         B (Length_At + 1) := U8 (Payload_Length (C) / 2 ** U8_Bits mod 2 ** U8_Bits);
         B (Length_At + 2) := U8 (Payload_Length (C) mod 2 ** U8_Bits);
      else
         B (Length_At) := U8 (Payload_Length (C) mod 2 ** U8_Bits);
      end if;
      pragma Assert (for all J in At_Offset .. Body_At - 1 => B (J) = Counted_Fixed_Byte (C, J - At_Offset));
      if Head > Body_At - At_Offset then
         for T in Offset range 0 .. Rect_Half - 1 loop
            B (Body_At + T) := Be_Byte (C.A, Be32_Word, T);
            B (Body_At + Rect_Half + T) := Be_Byte (C.B, Be32_Word, T);
            pragma Loop_Invariant
              (for all U in 0 .. T =>
                 B (Body_At + U) = Be_Byte (C.A, Be32_Word, U)
                 and then B (Body_At + Rect_Half + U) = Be_Byte (C.B, Be32_Word, U));
            pragma Loop_Invariant
              (for all J in At_Offset .. Body_At - 1 => B (J) = Counted_Fixed_Byte (C, J - At_Offset));
            pragma Loop_Invariant
              (for all J in B'Range => (if J < At_Offset or else J >= At_Offset + Head then B (J) = B'Loop_Entry (J)));
         end loop;
      end if;
   end Put_Counted_Head;

   procedure Put_Ref_Head (C : Cell; B : in out Bytes; At_Offset : Offset) is
   begin
      Put_Pair (C, B, At_Offset);
      B (At_Offset + Count_At) := Ref_Items;
      B (At_Offset + List_Tag_At) := Oid_Tag;
      pragma Assert (for all J in At_Offset .. At_Offset + List_Head - 1 => B (J) = Ref_Byte (C, J - At_Offset));
      Put_Oid (C.A, Alternate_Form (C), B, At_Offset + List_Head);
   end Put_Ref_Head;

   procedure Put_Open_Head (C : Cell; B : in out Bytes; At_Offset : Offset) is
   begin
      Put_Pair (C, B, At_Offset);
      B (At_Offset + Count_At) := Open_Items;
      B (At_Offset + List_Tag_At) := Long_Tag;
      B (At_Offset + List_Head) := Be_Byte (C.A, Be16_Word, 0);
      B (At_Offset + List_Head + 1) := Be_Byte (C.A, Be16_Word, 1);
      B (At_Offset + List_Head + Class_Size) := Oid_Tag;
      pragma Assert (for all J in At_Offset .. At_Offset + Open_Oid_At - 1 => B (J) = Open_Byte (C, J - At_Offset));
      Put_Oid (C.B, Alternate_Form (C), B, At_Offset + Open_Oid_At);
   end Put_Open_Head;

   procedure Put_Item_Head (C : Cell; B : in out Bytes; At_Offset : Offset) is
   begin
      B (At_Offset) := C.Lead;
      if C.Lead = Oid_Tag then
         Put_Oid (C.A, Alternate_Form (C), B, At_Offset + 1);
      else
         B (At_Offset + 1) := Be_Byte (C.A, Be16_Word, 0);
         B (At_Offset + 2) := Be_Byte (C.A, Be16_Word, 1);
      end if;
   end Put_Item_Head;

   procedure Put_Scalar_Head (C : Cell; B : in out Bytes; At_Offset : Offset) is
   begin
      Put_Pair (C, B, At_Offset);
      for T in 0 .. Scalar_Width (C) - 1 loop
         B (At_Offset + Pair_Length + T) := Value_Byte (C, T);
         pragma Loop_Invariant
           (for all J in At_Offset + Pair_Length .. At_Offset + Pair_Length + T =>
              B (J) = Value_Byte (C, J - At_Offset - Pair_Length));
         pragma Loop_Invariant
           (for all J in At_Offset .. At_Offset + Pair_Length - 1 => B (J) = Pair_Byte (C, J - At_Offset));
         pragma Loop_Invariant
           (for all J in B'Range =>
              (if J < At_Offset or else J > At_Offset + Pair_Length + T then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put_Scalar_Head;

   procedure Put_Words_Head (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) is
      Items_At : constant Offset := At_Offset + Typed_Head;
   begin
      Put_Pair (C, B, At_Offset);
      B (At_Offset + Count_At) := U8 (Elements (C) mod 2 ** U8_Bits);
      pragma Assert (Record_Image (C, Pool, B, At_Offset, Typed_Head));
      if Has (C.Tag, Short) then
         B (Items_At) := Short_Tag;
         return;
      end if;
      for E in 0 .. Elements (C) - 1 loop
         B (Items_At + Long_Element * E) := Item_Tag (C);
         B (Items_At + Long_Element * E + 1) := Pool (First (C) + Element_Size * E);
         B (Items_At + Long_Element * E + 2) := Pool (First (C) + Element_Size * E + 1);
         Lemma_Long_Words (C, Pool, E);
         pragma Assert
           (for all J in Items_At + Long_Element * E .. Items_At + Long_Element * E + 2 =>
              B (J) = Record_Byte (C, Pool, J - At_Offset));
         pragma Loop_Invariant (Record_Image (C, Pool, B, At_Offset, Typed_Head + Long_Element * (E + 1)));
         pragma Loop_Invariant
           (for all J in B'Range =>
              (if J < At_Offset or else J >= Items_At + Long_Element * (E + 1) then B (J) = B'Loop_Entry (J)));
      end loop;
   end Put_Words_Head;

   procedure Put_Record_Head (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) is
   begin
      Lemma_Record_Payload (C, Pool);
      case Kind_Of (C) is
         when Scalar =>
            Lemma_Scalar_Bytes (C, Pool);
            Put_Scalar_Head (C, B, At_Offset);
            pragma Assert (Record_Image (C, Pool, B, At_Offset, Record_Head (C)));
         when Counted | Counted_Text | Rect | Real =>
            Lemma_Counted_Bytes (C, Pool);
            Put_Counted_Head (C, B, At_Offset, Record_Head (C));
            pragma Assert (Record_Image (C, Pool, B, At_Offset, Record_Head (C)));
         when Ref =>
            Lemma_Ref_Bytes (C, Pool);
            Put_Ref_Head (C, B, At_Offset);
            pragma Assert (Record_Image (C, Pool, B, At_Offset, Record_Head (C)));
         when Open =>
            Lemma_Open_Bytes (C, Pool);
            Put_Open_Head (C, B, At_Offset);
            pragma Assert (Record_Image (C, Pool, B, At_Offset, Record_Head (C)));
         when Words =>
            Put_Words_Head (C, Pool, B, At_Offset);
         when others =>
            Lemma_Item_Bytes (C, Pool);
            Put_Item_Head (C, B, At_Offset);
            pragma Assert (Record_Image (C, Pool, B, At_Offset, Record_Head (C)));
      end case;
   end Put_Record_Head;

   function Head_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Head : Offset) return Boolean is
   begin
      for T in 0 .. Head - 1 loop
         if Record_Byte (C, Pool, T) /= File (P + T) then
            return False;
         end if;
         pragma Loop_Invariant (for all U in 0 .. T => Record_Byte (C, Pool, U) = File (P + U));
      end loop;
      return True;
   end Head_Matches;

   function Bytes_Match (Pool : Bytes; From : Offset; File : Bytes; P : Offset; Length : Offset) return Boolean is
   begin
      for T in 0 .. Length - 1 loop
         if Pool (From + T) /= File (P + T) then
            return False;
         end if;
         pragma Loop_Invariant (for all U in 0 .. T => Pool (From + U) = File (P + U));
      end loop;
      return True;
   end Bytes_Match;

   function Head_Image_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Head : Offset) return Boolean with
     Pre  =>
       Kind_Of (C) in Record_Kind
       and then Heap_Sound (C, Pool)
       and then Head = Record_Head (C)
       and then Head <= Record_Size (C)
       and then Head <= Max_Head
       and then Octets.Fits (File, P, Head),
     Post => Head_Image_Matches'Result = (for all T in 0 .. Head - 1 => Record_Byte (C, Pool, T) = File (P + T));

   function Head_Image_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Head : Offset) return Boolean is
      Image : Bytes (0 .. Max_Head - 1) := [others => 0];
   begin
      Put_Record_Head (C, Pool, Image, 0);
      return Bytes_Match (Image, 0, File, P, Head);
   end Head_Image_Matches;

   function Record_Matches (C : Cell; Pool : Bytes; File : Bytes; P : Offset; Len : Offset) return Boolean is
      Head : Offset;
      Head_Ok : Boolean;
      Body_Ok : Boolean;
   begin
      if not Heap_Sound (C, Pool) or else Record_Size (C) /= Len then
         return False;
      end if;
      Lemma_Record_Payload (C, Pool);
      Head := Record_Head (C);
      if Head <= Max_Head then
         Head_Ok := Head_Image_Matches (C, Pool, File, P, Head);
      else
         Head_Ok := Head_Matches (C, Pool, File, P, Head);
      end if;
      if not Head_Ok then
         pragma Assert (not (for all T in 0 .. Head - 1 => Record_Byte (C, Pool, T) = File (P + T)));
         return False;
      end if;
      if Head = Len then
         return True;
      end if;
      Body_Ok := Tail_Matches (Pool, First (C), File, P, Head, Len);
      pragma Assert
        (Body_Ok = (for all T in Head .. Len - 1 => Record_Byte (C, Pool, T) = File (P + T)));
      return Body_Ok;
   end Record_Matches;

   procedure Put_Record (C : Cell; Pool : Bytes; B : in out Bytes; At_Offset : Offset) is
      Size : constant Offset := Record_Size (C);
      Head : constant Offset := Record_Head (C);
   begin
      Lemma_Record_Payload (C, Pool);
      Put_Record_Head (C, Pool, B, At_Offset);
      if Head < Size then
         B (At_Offset + Head .. At_Offset + Size - 1) := Pool (First (C) .. First (C) + (Size - Head) - 1);
         pragma Assert
           (for all J in At_Offset + Head .. At_Offset + Size - 1 => B (J) = Pool (First (C) + (J - At_Offset - Head)));
         pragma Assert
           (for all J in At_Offset + Head .. At_Offset + Size - 1 => B (J) = Record_Byte (C, Pool, J - At_Offset));
      end if;
      pragma Assert (Record_Image (C, Pool, B, At_Offset, Head));
   end Put_Record;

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

   procedure Lemma_Head_Kept (S : Store; Pool : Bytes; I : Position; K : Offset) is
   begin
      if K > 0 then
         pragma Assert (Prefix_Size (S, I, K - 1) <= Prefix_Size (S, I, K));
         Lemma_Head_Kept (S, Pool, I, K - 1);
      end if;
   end Lemma_Head_Kept;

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
