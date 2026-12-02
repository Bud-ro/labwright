with Lw.Images.Frames;
with Lw.Images.Writer;

package body Lw.Images.Reader is

   function Within (A : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
     (At_Offset <= A'Length and then Count <= A'Length - At_Offset);

   procedure Read (File : Bytes; At_Offset : Offset; Value : out Offset; Ok : in out Boolean) with
     Post => Value <= U32_Last and then (if Ok then Ok'Old);

   procedure Append (S : in out Store; Count : in out Offset; C : Cell; Ok : in out Boolean) with
     Pre  => Count <= S'Length,
     Post => Count <= S'Length and then Count >= Count'Old and then (if Ok then Ok'Old);

   procedure Append_Bytes
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Start      : out U32;
      Ok         : in out Boolean)
   with
     Pre  => Byte_Count <= Pool'Length,
     Post => Byte_Count <= Pool'Length and then (if Ok then Ok'Old);

   procedure Sort (Order : in out Words; Count : Offset; Keys : Words; Bound : Offset) with
     Pre  =>
       Count <= Order'Length
       and then Bound <= Keys'Length
       and then (for all J in 0 .. Count - 1 => Order (J) < U64 (Bound)),
     Post => (for all J in 0 .. Count - 1 => Order (J) < U64 (Bound));

   function Int_Cell (W : Word; Value : U32) return Cell is
     ((K => Code (Int), Lead => Word'Pos (W), Tag => 0, A => Value, B => 0));

   function Parent_Cell (K : Kind; First_Child : Offset; Children : Offset) return Cell is
     ((K => Code (K), Lead => 0, Tag => 0, A => U32 (First_Child), B => U32 (Children)))
   with Pre => First_Child <= U32_Last and then Children <= U32_Last;

   procedure Read (File : Bytes; At_Offset : Offset; Value : out Offset; Ok : in out Boolean) is
   begin
      if Within (File, At_Offset, Word_Size) then
         Value := Offset (Get_Word (File, At_Offset));
      else
         Value := 0;
         Ok := False;
      end if;
   end Read;

   procedure Append (S : in out Store; Count : in out Offset; C : Cell; Ok : in out Boolean) is
   begin
      if Count < S'Length then
         S (Count) := C;
         Count := Count + 1;
      else
         Ok := False;
      end if;
   end Append;

   procedure Append_Bytes
     (File       : Bytes;
      From       : Offset;
      Length     : Offset;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Start      : out U32;
      Ok         : in out Boolean)
   is
   begin
      Start := 0;
      if not Within (File, From, Length)
        or else Length > Pool'Length - Byte_Count
        or else Byte_Count > U32_Last
      then
         Ok := False;
         return;
      end if;
      Start := U32 (Byte_Count);
      for T in 0 .. Length - 1 loop
         Pool (Byte_Count + T) := File (From + T);
      end loop;
      Byte_Count := Byte_Count + Length;
   end Append_Bytes;

   procedure Sort (Order : in out Words; Count : Offset; Keys : Words; Bound : Offset) is
      J : Offset;
      Held : U64;
   begin
      for I in 1 .. Count - 1 loop
         J := I;
         while J > 0 and then Keys (Position (Order (J - 1))) > Keys (Position (Order (J))) loop
            pragma Loop_Invariant (J in 1 .. I);
            pragma Loop_Invariant (for all U in 0 .. Count - 1 => Order (U) < U64 (Bound));
            pragma Loop_Variant (Decreases => J);
            Held := Order (J - 1);
            Order (J - 1) := Order (J);
            Order (J) := Held;
            J := J - 1;
         end loop;
         pragma Loop_Invariant (for all U in 0 .. Count - 1 => Order (U) < U64 (Bound));
      end loop;
   end Sort;

   procedure Collect_Named (Name_Offsets : Words; Total : Offset; Order : in out Words; Named : out Offset) with
     Pre  => Total <= Order'Length and then Total <= Name_Offsets'Length,
     Post => Named <= Total and then (for all U in 0 .. Named - 1 => Order (U) < U64 (Total));

   procedure Collect_Named (Name_Offsets : Words; Total : Offset; Order : in out Words; Named : out Offset) is
   begin
      Named := 0;
      for K in 0 .. Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed then
            Order (Named) := U64 (K);
            Named := Named + 1;
         end if;
         pragma Loop_Invariant (Named <= K + 1);
         pragma Loop_Invariant (for all U in 0 .. Named - 1 => Order (U) < U64 (Total));
      end loop;
   end Collect_Named;

   procedure Decode
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Root         : out Position;
      Ok           : out Boolean)
   with Post => Cell_Count <= S'Length and then Byte_Count <= Pool'Length and then (if Ok then Root < Cell_Count);

   procedure Decode
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Root         : out Position;
      Ok           : out Boolean)
   is
      Capacity : constant Offset :=
        Offset'Min (Order'Length, Offset'Min (Sec_Rels'Length, Offset'Min (Name_Offsets'Length, U32_Last)));
      Info : Offset;
      List_Rel : Offset;
      Names_Rel : Offset;
      List_At : Offset;
      Names_At : Offset;
      Reserved : array (0 .. 2) of Offset := [others => 0];
      Last_Block : Offset;
      Block_Total : Offset;
      Section_Total : Offset := 0;
      Entry_At : Offset;
      Last_Section : Offset;
      Desc_Rel : Offset;
      Desc_At : Offset;
      Id : Offset;
      Name_Offset : Offset;
      Sec_Rel : Offset;
      Word16 : Offset;
      Body_Length : Offset;
      Name_Length : Offset;
      Start : U32;
      Run : Offset;
      Section_Base : Offset;
      Block_Base : Offset;
      Data_Base : Offset := 0;
      Data_Length : Offset := 0;
      Name_Base : Offset := 0;
      Name_Length_Total : Offset := 0;
      Named_Total : Offset;
      Next_Named : Offset;
      Identity : Boolean;
      Tag : Offset;
      Image_Base : Offset;
   begin
      Cell_Count := 0;
      Byte_Count := 0;
      Root := 0;
      Ok := File'Length >= Header_Size;
      if not Ok then
         return;
      end if;
      Read (File, Info_Offset_At, Info, Ok);
      Read (File, Info + Block_List_Rel_At, List_Rel, Ok);
      Read (File, Info + Name_Table_Rel_At, Names_Rel, Ok);
      Read (File, Info + Reserved_0_At, Reserved (0), Ok);
      Read (File, Info + Reserved_1_At, Reserved (1), Ok);
      Read (File, Info + Reserved_2_At, Reserved (2), Ok);
      List_At := Info + List_Rel;
      Names_At := Info + Names_Rel;
      Read (File, List_At, Last_Block, Ok);
      if not Ok or else Last_Block >= File'Length / Entry_Size then
         Ok := False;
         return;
      end if;
      Block_Total := Last_Block + 1;

      for Bk in 0 .. Block_Total - 1 loop
         Entry_At := List_At + Word_Size + Entry_Size * Bk;
         Read (File, Entry_At + Entry_Count_At, Last_Section, Ok);
         Read (File, Entry_At + Entry_Rel_At, Desc_Rel, Ok);
         if not Ok or else Last_Section >= Capacity - Section_Total then
            Ok := False;
            return;
         end if;
         for I in 0 .. Last_Section loop
            Desc_At := List_At + Desc_Rel + Descriptor_Size * I;
            Read (File, Desc_At + Word_At (Id_Word), Id, Ok);
            Read (File, Desc_At + Word_At (Name_Offset_Word), Name_Offset, Ok);
            Read (File, Desc_At + Word_At (Sec_Rel_Word), Sec_Rel, Ok);
            Read (File, Desc_At + Word_At (Last_Word), Word16, Ok);
            Read (File, Header_Size + Sec_Rel, Body_Length, Ok);
            if not Ok then
               return;
            end if;
            Sec_Rels (Section_Total) := U64 (Sec_Rel);
            Name_Offsets (Section_Total) := U64 (Name_Offset);
            Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Id)), Ok);
            Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Word16)), Ok);
            Append_Bytes (File, Header_Size + Sec_Rel + Word_Size, Body_Length, Pool, Byte_Count, Start, Ok);
            Append (S, Cell_Count, (K => Code (Opaque), Lead => 0, Tag => 0, A => Start, B => U32 (Body_Length)), Ok);
            if U32 (Name_Offset) /= Unnamed then
               if not Within (File, Names_At + Name_Offset, 1) then
                  Ok := False;
                  return;
               end if;
               Name_Length := Offset (File (Names_At + Name_Offset));
               Append_Bytes (File, Names_At + Name_Offset + 1, Name_Length, Pool, Byte_Count, Start, Ok);
               Append
                 (S,
                  Cell_Count,
                  (K => Code (Text), Lead => Prefix'Pos (Pascal), Tag => 0, A => Start, B => U32 (Name_Length)),
                  Ok);
            end if;
            if not Ok then
               return;
            end if;
            Section_Total := Section_Total + 1;
            pragma Loop_Invariant (Section_Total <= Capacity and then Section_Total <= U32_Last);
            pragma Loop_Invariant (Section_Total - Section_Total'Loop_Entry = I + 1);
            pragma Loop_Invariant (Cell_Count <= S'Length and then Byte_Count <= Pool'Length);
         end loop;
         pragma Loop_Invariant (Section_Total <= Capacity);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Byte_Count <= Pool'Length);
      end loop;

      if Cell_Count > U32_Last then
         Ok := False;
         return;
      end if;
      Section_Base := Cell_Count;
      Run := 0;
      for K in 0 .. Section_Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed then
            Append (S, Cell_Count, Parent_Cell (Section, Run, Named_Arity), Ok);
            Run := Run + Named_Arity;
         else
            Append (S, Cell_Count, Parent_Cell (Section, Run, Plain_Arity), Ok);
            Run := Run + Plain_Arity;
         end if;
         if not Ok or else Run > U32_Last then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant (Run <= U32_Last and then Cell_Count <= S'Length);
      end loop;

      Block_Base := Cell_Count;
      for Bk in 0 .. Block_Total - 1 loop
         Entry_At := List_At + Word_Size + Entry_Size * Bk;
         Read (File, Entry_At, Tag, Ok);
         Read (File, Entry_At + Entry_Count_At, Last_Section, Ok);
         if not Ok or else Last_Section >= U32_Last then
            Ok := False;
            return;
         end if;
         Append (S, Cell_Count, (K => Code (Block), Lead => 0, Tag => 0, A => U32 (Tag), B => U32 (Last_Section + 1)), Ok);
         pragma Loop_Invariant (Cell_Count <= S'Length);
      end loop;

      for J in 0 .. Section_Total - 1 loop
         Order (J) := U64 (J);
         pragma Loop_Invariant (for all U in 0 .. J => Order (U) < U64 (Section_Total));
      end loop;
      pragma Assert (Section_Total <= Sec_Rels'Length);
      Sort (Order, Section_Total, Sec_Rels, Section_Total);
      Identity := True;
      for J in 0 .. Section_Total - 1 loop
         if Order (J) /= U64 (J) then
            Identity := False;
         end if;
      end loop;
      if not Identity then
         Data_Base := Cell_Count;
         Data_Length := Section_Total;
         for J in 0 .. Section_Total - 1 loop
            Append (S, Cell_Count, Int_Cell (Be32_Word, U32'Mod (Order (J))), Ok);
            pragma Loop_Invariant (Cell_Count <= S'Length);
         end loop;
      end if;

      Collect_Named (Name_Offsets, Section_Total, Order, Named_Total);
      Sort (Order, Named_Total, Name_Offsets, Section_Total);
      Identity := True;
      Next_Named := 0;
      for K in 0 .. Section_Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed and then Next_Named < Named_Total then
            if Order (Next_Named) /= U64 (K) then
               Identity := False;
            end if;
            Next_Named := Next_Named + 1;
         end if;
         pragma Loop_Invariant (Next_Named <= Named_Total);
      end loop;
      if not Identity then
         Name_Base := Cell_Count;
         Name_Length_Total := Section_Total;
         Next_Named := 0;
         for K in 0 .. Section_Total - 1 loop
            if U32'Mod (Name_Offsets (K)) /= Unnamed and then Next_Named < Named_Total then
               Append (S, Cell_Count, Int_Cell (Be32_Word, U32'Mod (Order (Next_Named))), Ok);
               Next_Named := Next_Named + 1;
            else
               Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (K)), Ok);
            end if;
            pragma Loop_Invariant (Next_Named <= Named_Total and then Cell_Count <= S'Length);
         end loop;
      end if;

      if not Ok
        or else Cell_Count > U32_Last
        or else Name_Base > U32_Last
        or else Data_Base > U32_Last
        or else Block_Base > U32_Last
        or else Section_Total > U32_Last
        or else Block_Total > U32_Last
      then
         Ok := False;
         return;
      end if;
      Image_Base := Cell_Count;
      Append
        (S,
         Cell_Count,
         Int_Cell (Be16_Word, Shift_Left (U32 (File (Format_Version_At)), U8_Bits) or U32 (File (Format_Version_At + 1))),
         Ok);
      Append (S, Cell_Count, Int_Cell (Be32_Word, Get_Word (File, File_Type_At)), Ok);
      Append (S, Cell_Count, Int_Cell (Be32_Word, Get_Word (File, Creator_At)), Ok);
      for X in Reserved'Range loop
         Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Reserved (X))), Ok);
         pragma Loop_Invariant (Cell_Count <= S'Length);
      end loop;
      Append (S, Cell_Count, Parent_Cell (List, Name_Base, Name_Length_Total), Ok);
      Append (S, Cell_Count, Parent_Cell (List, Data_Base, Data_Length), Ok);
      Append (S, Cell_Count, Parent_Cell (List, Block_Base, Block_Total), Ok);
      Append (S, Cell_Count, Parent_Cell (List, Section_Base, Section_Total), Ok);
      Append (S, Cell_Count, Parent_Cell (Image, Image_Base, Image_Arity), Ok);
      if not Ok or else Cell_Count = 0 then
         Ok := False;
         return;
      end if;
      Root := Cell_Count - 1;
   end Decode;

   procedure Parse
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Scratch      : in out Bytes;
      Root         : out Position;
      Result       : out Status)
   is
      Decoded : Boolean;
   begin
      Decode (File, S, Cell_Count, Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Root, Decoded);
      if not Decoded then
         Result := Malformed;
         return;
      end if;
      Writer.Emit (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, Scratch, Sec_Rels, Name_Offsets, Result);
      if Result /= Ok then
         Result := Not_Reproduced;
      elsif Scratch /= File then
         Result := Not_Reproduced;
      else
         Frames.Whole (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, Scratch, File);
      end if;
   end Parse;

end Lw.Images.Reader;
