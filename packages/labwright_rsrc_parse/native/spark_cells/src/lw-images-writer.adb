with Lw.Cells.Writer;
with Lw.Images.Frames;

package body Lw.Images.Writer is

   procedure Check_Blocks (S : Store; R : Position; Ok : out Boolean) with
     Pre  => Shaped (S, R),
     Post => Ok = Blocks_Placed (S, R);

   procedure Put_Data
     (S        : Store;
      Pool     : Bytes;
      R        : Position;
      B        : in out Bytes;
      Sec_Rels : in out Words;
      Info     : out Offset;
      Result   : out Status)
   with
     Pre  => Shaped (S, R) and then Sound (S, Pool) and then Sec_Rels'Length >= Section_Count (S, R),
     Post =>
       (if Result = Ok
        then
          Permuted (S, R, Data_Order)
          and then Data_Placed (S, R)
          and then Info = Info_At (S, R)
          and then Info <= B'Length
          and then Data_Image (S, Pool, R, B)
          and then
            (for all K in 0 .. Section_Count (S, R) - 1 =>
               Sec_Rels (K) = U64 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size)))
       and then
         (if Permuted (S, R, Data_Order) and then Data_Placed (S, R) and then Info_At (S, R) <= B'Length
          then Result = Ok);

   procedure Put_Section
     (S : Store; Pool : Bytes; R : Position; B : in out Bytes; J : Offset; Pos : Offset; Length : Offset; Next : Offset)
   with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then J in 0 .. Section_Count (S, R) - 1
       and then Pos = Data_At (S, R, J)
       and then Next = Data_At (S, R, J + 1)
       and then Next <= U32_Last
       and then Next <= B'Length
       and then Pos <= Next
       and then Length = Content_Size (S, R, Order_Of (S, R, Data_Order, J))
       and then Length <= U32_Last
       and then Section_End (S, R, J) = Pos + Word_Size + Content_Size (S, R, Order_Of (S, R, Data_Order, J))
       and then Section_End (S, R, J) <= Next,
     Post => Section_Image (S, Pool, R, B, J) and then Octets.Unchanged_Outside (B'Old, B, Pos, Next - Pos);

   procedure Put_Names
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Table        : Offset;
      Name_Offsets : in out Words;
      Last         : out Offset;
      Result       : out Status)
   with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Name_Offsets'Length >= Section_Count (S, R)
       and then Table = Table_At (S, R)
       and then Table <= U32_Last
       and then Table <= B'Length,
     Post =>
       Octets.Unchanged_Outside (B'Old, B, Table, B'Length - Table)
       and then
         (if Result = Ok
          then
            Permuted (S, R, Name_Order)
            and then (for all J in 0 .. Section_Count (S, R) => Name_At (S, R, J) <= Name_At (S, R, Section_Count (S, R)))
            and then Last = Names_End (S, R)
            and then Last <= U32_Last
            and then Last <= B'Length
            and then Names_Image (S, Pool, R, B)
            and then
              (for all K in 0 .. Section_Count (S, R) - 1 =>
                 Name_Offsets (K) = U64 (Name_At (S, R, Rank (S, R, Name_Order, K)))))
       and then
         (if Permuted (S, R, Name_Order) and then Names_Placed (S, R) and then Names_End (S, R) <= B'Length
          then Result = Ok);

   procedure Put_Info (S : Store; Pool : Bytes; R : Position; B : in out Bytes; Info : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Info = Info_At (S, R)
       and then Octets.Fits (B, Info, Entries_Rel)
       and then Table_Rel (S, R) <= U32_Last,
     Post =>
       Info_Image (S, Pool, R, B)
       and then Octets.Unchanged_Outside (B'Old, B, Info + Header_Size, Entries_Rel - Header_Size);

   procedure Put_Entries (S : Store; R : Position; B : in out Bytes; Info : Offset) with
     Pre  =>
       Entries_Ready (S, R)
       and then Info = Info_At (S, R)
       and then Info + Descriptor_Rel (S, R, 0) <= B'Length,
     Post =>
       Entries_Image (S, R, B)
       and then
         Octets.Unchanged_Outside (B'Old, B, Info + Entries_Rel, Descriptor_Rel (S, R, 0) - Entries_Rel);

   procedure Put_Entry (S : Store; R : Position; B : in out Bytes; Info : Offset; Bk : Offset; Sum : Offset) with
     Pre  =>
       Entries_Ready (S, R)
       and then Bk in 0 .. Block_Count (S, R) - 1
       and then Info = Info_At (S, R)
       and then Info + Descriptor_Rel (S, R, 0) <= B'Length
       and then Sum = Before (S, R, Bk),
     Post =>
       Entry_Image (S, R, B, Bk) and then Octets.Unchanged_Outside (B'Old, B, Info + Entry_Rel (Bk), Entry_Size);

   procedure Put_Slot (S : Store; R : Position; B : in out Bytes; Info : Offset; K : Offset; Sec_Rel : U64; Name_Offset : U64)
   with
     Pre  =>
       Descriptors_Ready (S, R)
       and then K in 0 .. Section_Count (S, R) - 1
       and then Info = Info_At (S, R)
       and then Info + Table_Rel (S, R) <= B'Length
       and then Sec_Rel = U64 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size)
       and then Name_Offset = U64 (Name_At (S, R, Rank (S, R, Name_Order, K))),
     Post =>
       Slot_Image (S, R, B, K)
       and then Octets.Unchanged_Outside (B'Old, B, Info + Descriptor_Rel (S, R, K), Descriptor_Size);

   procedure Put_Descriptors
     (S            : Store;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   with
     Pre  =>
       Descriptors_Ready (S, R)
       and then Info = Info_At (S, R)
       and then Info + Table_Rel (S, R) <= B'Length
       and then Sec_Rels'Length >= Section_Count (S, R)
       and then Name_Offsets'Length >= Section_Count (S, R)
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Sec_Rels (K) = U64 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size))
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Name_Offsets (K) = U64 (Name_At (S, R, Rank (S, R, Name_Order, K)))),
     Post =>
       Descriptors_Image (S, R, B)
       and then
         Octets.Unchanged_Outside
           (B'Old, B, Info + Descriptor_Rel (S, R, 0), Table_Rel (S, R) - Descriptor_Rel (S, R, 0));

   procedure Put_Table
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   with
     Pre  =>
       Descriptors_Ready (S, R)
       and then Sound (S, Pool)
       and then Blocks_Placed (S, R)
       and then Info = Info_At (S, R)
       and then Info + Table_Rel (S, R) <= B'Length
       and then Table_Rel (S, R) <= U32_Last
       and then Sec_Rels'Length >= Section_Count (S, R)
       and then Name_Offsets'Length >= Section_Count (S, R)
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Sec_Rels (K) = U64 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size))
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Name_Offsets (K) = U64 (Name_At (S, R, Rank (S, R, Name_Order, K)))),
     Post =>
       Info_Image (S, Pool, R, B)
       and then Entries_Image (S, R, B)
       and then Descriptors_Image (S, R, B)
       and then Octets.Unchanged_Outside (B'Old, B, Info + Header_Size, Table_Rel (S, R) - Header_Size);

   function Header_Words (B : Bytes; At_Offset : Offset; Info : Offset; Names : Offset; Upto : Natural) return Boolean
   is
     (Octets.Fits (B, At_Offset, Header_Size)
      and then Info in Header_Size .. Names
      and then Names <= U32_Last
      and then (for all J in At_Offset .. At_Offset + Magic_Length - 1 => B (J) = Magic (J - At_Offset))
      and then Word_Image (U32 (Info), B, At_Offset + Info_Offset_At)
      and then (if Upto >= 1 then Word_Image (U32 (Names - Info), B, At_Offset + Info_Size_At))
      and then (if Upto >= 2 then Word_Image (Header_Size, B, At_Offset + Data_Offset_At))
      and then (if Upto >= 3 then Word_Image (U32 (Info - Header_Size), B, At_Offset + Data_Size_At)))
   with Ghost;

   procedure Put_Header
     (S : Store; Pool : Bytes; R : Position; B : in out Bytes; At_Offset : Offset; Info : Offset; Names : Offset)
   with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then Info = Info_At (S, R)
       and then Names = Names_End (S, R)
       and then Octets.Fits (B, At_Offset, Header_Size),
     Post =>
       Header_Image (S, Pool, R, B, At_Offset)
       and then Octets.Unchanged_Outside (B'Old, B, At_Offset, Header_Size);

   procedure Put_Copy (S : Store; Pool : Bytes; R : Position; B : in out Bytes; Info : Offset; Names : Offset) with
     Pre  =>
       Shaped (S, R)
       and then Sound (S, Pool)
       and then Data_Placed (S, R)
       and then Names_Placed (S, R)
       and then Info = Info_At (S, R)
       and then Names = Names_End (S, R)
       and then Octets.Fits (B, Info, Header_Size),
     Post => Copy_Image (S, Pool, R, B) and then Octets.Unchanged_Outside (B'Old, B, Info, Header_Size);

   procedure Put_Rest
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Names        : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   with
     Pre  =>
       Well_Formed (S, Pool, R)
       and then Info = Info_At (S, R)
       and then Names = Names_End (S, R)
       and then B'Length = Image_End (S, R)
       and then Data_Image (S, Pool, R, B)
       and then Names_Image (S, Pool, R, B)
       and then Trailer_Image (S, Pool, R, B)
       and then Sec_Rels'Length >= Section_Count (S, R)
       and then Name_Offsets'Length >= Section_Count (S, R)
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Sec_Rels (K) = U64 (Data_At (S, R, Rank (S, R, Data_Order, K)) - Header_Size))
       and then
         (for all K in 0 .. Section_Count (S, R) - 1 =>
            Name_Offsets (K) = U64 (Name_At (S, R, Rank (S, R, Name_Order, K)))),
     Post => Image_Encodes (S, Pool, R, B);

   procedure Check_Blocks (S : Store; R : Position; Ok : out Boolean) is
      N : constant Offset := Section_Count (S, R);
      Sum : Offset := 0;
      Size_Of_Block : Offset;
   begin
      Ok := False;
      Lemma_Before_First (S, R);
      for Bk in 0 .. Block_Count (S, R) - 1 loop
         Lemma_Before_Step (S, R, Bk);
         Size_Of_Block := Count (S (Block_Cell (S, R, Bk)));
         if Size_Of_Block > N - Sum then
            return;
         end if;
         Sum := Sum + Size_Of_Block;
         pragma Loop_Invariant (Sum = Before (S, R, Bk + 1) and then Sum <= N);
         pragma Loop_Invariant (for all U in 0 .. Bk + 1 => Before (S, R, U) <= Sum);
      end loop;
      Ok := Sum = N;
   end Check_Blocks;

   procedure Put_Data
     (S        : Store;
      Pool     : Bytes;
      R        : Position;
      B        : in out Bytes;
      Sec_Rels : in out Words;
      Info     : out Offset;
      Result   : out Status)
   is
      N : constant Offset := Section_Count (S, R);
      Pos : Offset := Header_Size;
      K : Offset;
      Content_Cell : Position;
      Length : Offset;
      Ends : Offset;
      Next : Offset;
      Before : Bytes := B with Ghost;
   begin
      Info := Header_Size;
      Result := Wrong_Size;
      if B'Length < Header_Size then
         pragma Assert (not Data_Placed (S, R) or else Info_At (S, R) > B'Length);
         return;
      end if;
      Result := Malformed;
      for X in 0 .. N - 1 loop
         Sec_Rels (X) := Unset;
         pragma Loop_Invariant (for all Y in 0 .. X => Sec_Rels (Y) = Unset);
      end loop;
      Lemma_Data_First (S, R);
      for J in 0 .. N - 1 loop
         K := Order_Of (S, R, Data_Order, J);
         Lemma_Data_Step (S, R, J);
         if Sec_Rels (K) /= Unset then
            pragma Assert (not Distinct_Upto (S, R, Data_Order, J + 1));
            return;
         end if;
         Content_Cell := Field (S, R, K, Content);
         Length := Lw.Cells.Writer.Measure (S, Content_Cell);
         if Length > U32_Last - Word_Size - Pos then
            pragma Assert (Section_End (S, R, J) > U32_Last);
            pragma Assert (not Data_Placed (S, R));
            Result := Too_Large;
            return;
         end if;
         Ends := Pos + Word_Size + Length;
         pragma Assert (Ends = Section_End (S, R, J));
         Next := Ends + Gap (S, R, J, Ends);
         pragma Assert (Next = Data_At (S, R, J + 1));
         if Next > U32_Last then
            pragma Assert (not Data_Placed (S, R));
            Result := Too_Large;
            return;
         end if;
         if Next > B'Length then
            pragma Assert (not Data_Placed (S, R) or else Info_At (S, R) > B'Length);
            Result := Wrong_Size;
            return;
         end if;
         Before := B;
         Put_Section (S, Pool, R, B, J, Pos, Length, Next);
         pragma Assert (Agree (Before, B, Header_Size, Pos));
         Frames.Sections (S, Pool, R, Before, B, J, Pos);
         Sec_Rels (K) := U64 (Pos - Header_Size);
         Pos := Next;
         pragma Loop_Invariant (Pos = Data_At (S, R, J + 1) and then Pos <= U32_Last and then Pos <= B'Length);
         pragma Loop_Invariant
           (for all U in 0 .. J + 1 => Header_Size <= Data_At (S, R, U) and then Data_At (S, R, U) <= Pos);
         pragma Loop_Invariant (for all U in 0 .. J => Section_Image (S, Pool, R, B, U));
         pragma Loop_Invariant
           (for all U in 0 .. J =>
              Sec_Rels (Order_Of (S, R, Data_Order, U)) = U64 (Data_At (S, R, U) - Header_Size));
         pragma Loop_Invariant
           (for all X in 0 .. N - 1 => (if Sec_Rels (X) /= Unset then Covers_Upto (S, R, Data_Order, X, J + 1)));
         pragma Loop_Invariant (Distinct_Upto (S, R, Data_Order, J + 1));
      end loop;
      for X in 0 .. N - 1 loop
         if Sec_Rels (X) = Unset then
            pragma Assert (not Covers (S, R, Data_Order, X));
            return;
         end if;
         pragma Assert (Covers (S, R, Data_Order, X));
         pragma Loop_Invariant (for all Y in 0 .. X => Covers (S, R, Data_Order, Y));
      end loop;
      Lemma_Data_Fold (S, Pool, R, B);
      Info := Pos;
      Result := Ok;
   end Put_Data;

   procedure Put_Section
     (S : Store; Pool : Bytes; R : Position; B : in out Bytes; J : Offset; Pos : Offset; Length : Offset; Next : Offset)
   is
      Content_Cell : constant Position := Field (S, R, Order_Of (S, R, Data_Order, J), Content);
      Middle : Bytes := B with Ghost;
   begin
      Lw.Cells.Writer.Put_Word (B, Pos, U32 (Length));
      Lw.Cells.Writer.Put (S, Pool, Content_Cell, B, Pos + Word_Size);
      pragma Assert (Word_Image (U32 (Length), B, Pos));
      Middle := B;
      Lw.Cells.Writer.Put_Zeros (B, Pos + Word_Size + Length, Next);
      Lemma_Encodes_Frame (S, Pool, Content_Cell, Middle, B, Pos + Word_Size);
      pragma Assert (Word_Image (U32 (Length), B, Pos));
      Lemma_Section_Fold (S, Pool, R, B, J);
   end Put_Section;

   procedure Put_Names
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Table        : Offset;
      Name_Offsets : in out Words;
      Last         : out Offset;
      Result       : out Status)
   is
      N : constant Offset := Section_Count (S, R);
      Pos : Offset := Table;
      K : Offset;
      Length : Offset;
      Before : Bytes := B with Ghost;
   begin
      Last := Table;
      Result := Malformed;
      for X in 0 .. N - 1 loop
         Name_Offsets (X) := Unset;
         pragma Loop_Invariant (for all Y in 0 .. X => Name_Offsets (Y) = Unset);
      end loop;
      Lemma_Name_First (S, R);
      for J in 0 .. N - 1 loop
         K := Order_Of (S, R, Name_Order, J);
         Lemma_Name_Step (S, R, J);
         if Name_Offsets (K) /= Unset then
            pragma Assert (not Distinct_Upto (S, R, Name_Order, J + 1));
            return;
         end if;
         Length := Name_Length (S, R, K);
         if Length > U32_Last - Pos then
            Result := Too_Large;
            return;
         end if;
         if Length > B'Length - Pos then
            Result := Wrong_Size;
            return;
         end if;
         Before := B;
         if Named (S, R, K) then
            Lemma_Leaf_Size (S, Field (S, R, K, Name));
            Lw.Cells.Writer.Put (S, Pool, Field (S, R, K, Name), B, Pos);
         end if;
         Frames.Names (S, Pool, R, Before, B, J, Pos);
         Lemma_Name_Fold (S, Pool, R, B, J);
         Name_Offsets (K) := U64 (Pos - Table);
         Pos := Pos + Length;
         pragma Loop_Invariant
           (Pos - Table = Name_At (S, R, J + 1) and then Pos <= U32_Last and then Pos <= B'Length);
         pragma Loop_Invariant (for all U in 0 .. J + 1 => Name_At (S, R, U) <= Name_At (S, R, J + 1));
         pragma Loop_Invariant (for all U in 0 .. J => Name_Image (S, Pool, R, B, U));
         pragma Loop_Invariant
           (for all U in 0 .. J => Name_Offsets (Order_Of (S, R, Name_Order, U)) = U64 (Name_At (S, R, U)));
         pragma Loop_Invariant
           (for all X in 0 .. N - 1 => (if Name_Offsets (X) /= Unset then Covers_Upto (S, R, Name_Order, X, J + 1)));
         pragma Loop_Invariant (Octets.Unchanged_Outside (B'Loop_Entry, B, Table, B'Length - Table));
         pragma Loop_Invariant (Distinct_Upto (S, R, Name_Order, J + 1));
      end loop;
      for X in 0 .. N - 1 loop
         if Name_Offsets (X) = Unset then
            pragma Assert (not Covers (S, R, Name_Order, X));
            return;
         end if;
         pragma Assert (Covers (S, R, Name_Order, X));
         pragma Loop_Invariant (for all Y in 0 .. X => Covers (S, R, Name_Order, Y));
      end loop;
      Lemma_Names_Fold (S, Pool, R, B);
      Last := Pos;
      Result := Ok;
   end Put_Names;

   procedure Put_Info (S : Store; Pool : Bytes; R : Position; B : in out Bytes; Info : Offset) is
   begin
      Lemma_Leaf_Size (S, Part (S, R, Reserved_0));
      Lemma_Leaf_Size (S, Part (S, R, Reserved_1));
      Lemma_Leaf_Size (S, Part (S, R, Reserved_2));
      Lw.Cells.Writer.Put_Word (B, Info + Block_List_Rel_At, Block_List_Rel);
      Lw.Cells.Writer.Put_Word (B, Info + Name_Table_Rel_At, U32 (Table_Rel (S, R)));
      pragma Assert (Word_Image (Block_List_Rel, B, Info + Block_List_Rel_At));
      Lw.Cells.Writer.Put_Word (B, Info + Block_List_Rel, U32 (Block_Count (S, R) - 1));
      pragma Assert
        (Word_Image (Block_List_Rel, B, Info + Block_List_Rel_At)
         and then Word_Image (U32 (Table_Rel (S, R)), B, Info + Name_Table_Rel_At));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Reserved_0), B, Info + Reserved_0_At);
      pragma Assert
        (Word_Image (Block_List_Rel, B, Info + Block_List_Rel_At)
         and then Word_Image (U32 (Table_Rel (S, R)), B, Info + Name_Table_Rel_At)
         and then Word_Image (U32 (Block_Count (S, R) - 1), B, Info + Block_List_Rel));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Reserved_1), B, Info + Reserved_1_At);
      pragma Assert
        (Word_Image (Block_List_Rel, B, Info + Block_List_Rel_At)
         and then Word_Image (U32 (Table_Rel (S, R)), B, Info + Name_Table_Rel_At)
         and then Word_Image (U32 (Block_Count (S, R) - 1), B, Info + Block_List_Rel)
         and then Encodes (S, Pool, Part (S, R, Reserved_0), B, Info + Reserved_0_At));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Reserved_2), B, Info + Reserved_2_At);
      pragma Assert
        (Word_Image (Block_List_Rel, B, Info + Block_List_Rel_At)
         and then Word_Image (U32 (Table_Rel (S, R)), B, Info + Name_Table_Rel_At)
         and then Word_Image (U32 (Block_Count (S, R) - 1), B, Info + Block_List_Rel)
         and then Encodes (S, Pool, Part (S, R, Reserved_0), B, Info + Reserved_0_At)
         and then Encodes (S, Pool, Part (S, R, Reserved_1), B, Info + Reserved_1_At));
      Lemma_Info_Fold (S, Pool, R, B);
   end Put_Info;

   procedure Put_Entry (S : Store; R : Position; B : in out Bytes; Info : Offset; Bk : Offset; Sum : Offset) is
      Block : constant Cell := S (Block_Cell (S, R, Bk));
      At_Offset : constant Offset := Info + Entry_Rel (Bk);
   begin
      pragma Assert (Sum <= Section_Count (S, R));
      Lw.Cells.Writer.Put_Word (B, At_Offset, Block.A);
      Lw.Cells.Writer.Put_Word (B, At_Offset + Entry_Count_At, Block.B - 1);
      pragma Assert (Word_Image (Block.A, B, At_Offset));
      Lw.Cells.Writer.Put_Word
        (B, At_Offset + Entry_Rel_At, U32 (Word_Size + Entry_Size * Block_Count (S, R) + Descriptor_Size * Sum));
      pragma Assert (Word_Image (Block.A, B, At_Offset) and then Word_Image (Block.B - 1, B, At_Offset + Entry_Count_At));
      Lemma_Entry_Fold (S, R, B, Bk);
   end Put_Entry;

   procedure Put_Entries (S : Store; R : Position; B : in out Bytes; Info : Offset) is
      Sum : Offset := 0;
      Before_Write : Bytes := B with Ghost;
   begin
      Lemma_Before_First (S, R);
      for Bk in 0 .. Block_Count (S, R) - 1 loop
         Lemma_Before_Step (S, R, Bk);
         Before_Write := B;
         Put_Entry (S, R, B, Info, Bk, Sum);
         Frames.Entries (S, R, Before_Write, B, Bk);
         Sum := Sum + Count (S (Block_Cell (S, R, Bk)));
         pragma Loop_Invariant (Sum = Before (S, R, Bk + 1));
         pragma Loop_Invariant (for all U in 0 .. Bk => Entry_Image (S, R, B, U));
         pragma Loop_Invariant
           (Octets.Unchanged_Outside (B'Loop_Entry, B, Info + Entries_Rel, Entry_Rel (Bk + 1) - Entries_Rel));
      end loop;
      Lemma_Entries_Fold (S, R, B);
   end Put_Entries;

   procedure Put_Slot
     (S : Store; R : Position; B : in out Bytes; Info : Offset; K : Offset; Sec_Rel : U64; Name_Offset : U64)
   is
   begin
      Lemma_Slot_Bounds (S, R, K);
      declare
         D : constant Descriptor :=
           (Section_Id  => S (Field (S, R, K, Id)).A,
            Name_Offset => (if Named (S, R, K) then U32 (Name_Offset) else Unnamed),
            Sec_Rel     => U32 (Sec_Rel),
            Word16      => S (Field (S, R, K, Word16)).A);
      begin
         pragma Assert (D = Descriptor_Of (S, R, K));
         Put_Descriptor (D, B, Info + Descriptor_Rel (S, R, K));
      end;
      Lemma_Slot_Fold (S, R, B, K);
   end Put_Slot;

   procedure Put_Descriptors
     (S            : Store;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   is
      Before_Write : Bytes := B with Ghost;
   begin
      for K in 0 .. Section_Count (S, R) - 1 loop
         Before_Write := B;
         Put_Slot (S, R, B, Info, K, Sec_Rels (K), Name_Offsets (K));
         Frames.Slots (S, R, Before_Write, B, K);
         pragma Loop_Invariant (for all U in 0 .. K => Slot_Image (S, R, B, U));
         pragma Loop_Invariant
           (Octets.Unchanged_Outside
              (B'Loop_Entry, B, Info + Descriptor_Rel (S, R, 0), Descriptor_Rel (S, R, K + 1) - Descriptor_Rel (S, R, 0)));
      end loop;
      Lemma_Descriptors_Fold (S, R, B);
   end Put_Descriptors;

   procedure Put_Table
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   is
      Snapshot : Bytes := B with Ghost;
   begin
      Lemma_Layout (S, R);
      Put_Info (S, Pool, R, B, Info);
      Snapshot := B;
      Put_Entries (S, R, B, Info);
      Frames.Info (S, Pool, R, Snapshot, B);
      Snapshot := B;
      Put_Descriptors (S, R, B, Info, Sec_Rels, Name_Offsets);
      Frames.Info (S, Pool, R, Snapshot, B);
      Frames.Entries_Area (S, R, Snapshot, B);
   end Put_Table;

   procedure Put_Header
     (S : Store; Pool : Bytes; R : Position; B : in out Bytes; At_Offset : Offset; Info : Offset; Names : Offset)
   is
   begin
      for T in Offset range 0 .. Magic_Length - 1 loop
         B (At_Offset + T) := Magic (T);
         pragma Loop_Invariant (for all J in At_Offset .. At_Offset + T => B (J) = Magic (J - At_Offset));
         pragma Loop_Invariant
           (for all J in B'Range => (if J < At_Offset or else J > At_Offset + T then B (J) = B'Loop_Entry (J)));
      end loop;
      Lemma_Layout (S, R);
      Lemma_Leaf_Size (S, Part (S, R, Format_Version));
      Lemma_Leaf_Size (S, Part (S, R, File_Type));
      Lemma_Leaf_Size (S, Part (S, R, Creator));
      Lw.Cells.Writer.Put_Word (B, At_Offset + Info_Offset_At, U32 (Info));
      Lw.Cells.Writer.Put_Word (B, At_Offset + Info_Size_At, U32 (Names - Info));
      pragma Assert (Header_Words (B, At_Offset, Info, Names, 1));
      Lw.Cells.Writer.Put_Word (B, At_Offset + Data_Offset_At, Header_Size);
      pragma Assert (Header_Words (B, At_Offset, Info, Names, 2));
      Lw.Cells.Writer.Put_Word (B, At_Offset + Data_Size_At, U32 (Info - Header_Size));
      pragma Assert (Header_Words (B, At_Offset, Info, Names, 3));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Format_Version), B, At_Offset + Format_Version_At);
      pragma Assert (Header_Words (B, At_Offset, Info, Names, 4));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, File_Type), B, At_Offset + File_Type_At);
      pragma Assert
        (Header_Words (B, At_Offset, Info, Names, 4)
         and then Encodes (S, Pool, Part (S, R, Format_Version), B, At_Offset + Format_Version_At));
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Creator), B, At_Offset + Creator_At);
      pragma Assert
        (Header_Words (B, At_Offset, Info, Names, 4)
         and then Encodes (S, Pool, Part (S, R, Format_Version), B, At_Offset + Format_Version_At)
         and then Encodes (S, Pool, Part (S, R, File_Type), B, At_Offset + File_Type_At));
      Lemma_Header_Fold (S, Pool, R, B, At_Offset);
   end Put_Header;

   procedure Put_Copy (S : Store; Pool : Bytes; R : Position; B : in out Bytes; Info : Offset; Names : Offset) is
   begin
      if Stored_Copy (S, R) then
         Lemma_Leaf_Size (S, Part (S, R, Info_Header));
         Lw.Cells.Writer.Put (S, Pool, Part (S, R, Info_Header), B, Info);
         pragma Assert (Copy_Image (S, Pool, R, B));
      else
         Put_Header (S, Pool, R, B, Info, Info, Names);
         pragma Assert (Copy_Image (S, Pool, R, B));
      end if;
   end Put_Copy;

   procedure Put_Rest
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Info         : Offset;
      Names        : Offset;
      Sec_Rels     : Words;
      Name_Offsets : Words)
   is
      Snapshot : Bytes := B with Ghost;
   begin
      Lemma_Layout (S, R);
      Put_Table (S, Pool, R, B, Info, Sec_Rels, Name_Offsets);
      Frames.Bodies (S, Pool, R, Snapshot, B);
      Snapshot := B;
      Put_Header (S, Pool, R, B, 0, Info, Names);
      Frames.Bodies (S, Pool, R, Snapshot, B);
      Frames.Table (S, Pool, R, Snapshot, B);
      Snapshot := B;
      Put_Copy (S, Pool, R, B, Info, Names);
      Frames.Bodies (S, Pool, R, Snapshot, B);
      Frames.Table (S, Pool, R, Snapshot, B);
      Frames.Header (S, Pool, R, Snapshot, B, 0);
   end Put_Rest;

   procedure Emit
     (S            : Store;
      Pool         : Bytes;
      R            : Position;
      B            : in out Bytes;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Result       : out Status)
   is
      Info : Offset;
      Table : Offset;
      Names : Offset;
      Tail : Offset;
      Blocks_Ok : Boolean;
      Snapshot : Bytes := B with Ghost;
   begin
      Result := Malformed;
      if not (Shaped (S, R) and then Is_Sound (S, Pool)) then
         return;
      end if;
      if Sec_Rels'Length < Section_Count (S, R) or else Name_Offsets'Length < Section_Count (S, R) then
         Result := No_Room;
         return;
      end if;
      if B'Length > U32_Last then
         Result := Too_Large;
         return;
      end if;
      Check_Blocks (S, R, Blocks_Ok);
      if not Blocks_Ok then
         return;
      end if;
      Put_Data (S, Pool, R, B, Sec_Rels, Info, Result);
      if Result /= Ok then
         return;
      end if;
      if Table_Rel (S, R) > U32_Last - Info then
         pragma Assert (not Names_Placed (S, R));
         Result := Too_Large;
         return;
      end if;
      Table := Info + Table_Rel (S, R);
      pragma Assert (Table = Table_At (S, R));
      if Table > B'Length then
         pragma Assert (Image_End (S, R) > B'Length);
         Result := Wrong_Size;
         return;
      end if;
      Snapshot := B;
      Put_Names (S, Pool, R, B, Table, Name_Offsets, Names, Result);
      if Result /= Ok then
         return;
      end if;
      Frames.Data_Area (S, Pool, R, Snapshot, B);
      Tail := Lw.Cells.Writer.Measure (S, Part (S, R, Trailer));
      if Tail /= B'Length - Names then
         pragma Assert (Image_End (S, R) /= B'Length);
         Result := Wrong_Size;
         return;
      end if;
      Snapshot := B;
      Lw.Cells.Writer.Put (S, Pool, Part (S, R, Trailer), B, Names);
      Frames.Data_Area (S, Pool, R, Snapshot, B);
      Frames.Names_Area (S, Pool, R, Snapshot, B);
      Put_Rest (S, Pool, R, B, Info, Names, Sec_Rels, Name_Offsets);
   end Emit;

end Lw.Images.Writer;
