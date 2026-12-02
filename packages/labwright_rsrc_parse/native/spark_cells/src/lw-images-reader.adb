with Lw.Images.Frames;
with Lw.Images.Writer;

package body Lw.Images.Reader is

   Max_Word : constant := U32_Last;

   Block_Diagram_Heap : constant := 16#4244_4862#;
   Front_Panel_Heap : constant := 16#4650_4862#;

   subtype Word_Value is Offset range 0 .. Max_Word;

   subtype Near is Offset range 0 .. 4 * Max_Word;

   function Within (A : Bytes; At_Offset : Offset; Count : Offset) return Boolean is
     (At_Offset <= A'Length and then Count <= A'Length - At_Offset);

   procedure Read (File : Bytes; At_Offset : Offset; Value : out Word_Value; Ok : in out Boolean) with
     Post => (if Ok then Ok'Old);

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

   function Run_Cell (K : Kind; First_Child : Offset; Children : Offset) return Cell is
     ((K => Code (K), Lead => 0, Tag => 0, A => U32 (First_Child), B => U32 (Children)))
   with Pre => First_Child <= U32_Last and then Children <= U32_Last;

   function Bytes_Cell (K : Kind; Lead : U8; Start : U32; Length : Offset) return Cell is
     ((K => Code (K), Lead => Lead, Tag => 0, A => Start, B => U32 (Length)))
   with Pre => Length <= U32_Last;

   function Empty_Cell return Cell is ((K => Code (List), Lead => 0, Tag => 0, A => 0, B => 0));

   procedure Read (File : Bytes; At_Offset : Offset; Value : out Word_Value; Ok : in out Boolean) is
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

   procedure Add_Section
     (File        : Bytes;
      Desc_At     : Near;
      Names_At    : Near;
      Is_Heap     : Boolean;
      S           : in out Store;
      Cell_Count  : in out Offset;
      Pool        : in out Bytes;
      Byte_Count  : in out Offset;
      Kids        : in out Store;
      Counts      : in out Heaps.Tally;
      Gate        : Boolean;
      Run_Start   : out Offset;
      Sec_Rel     : out Word_Value;
      Name_Offset : out Word_Value;
      Data_End    : in out Near;
      Ok          : in out Boolean)
   with
     Pre  => Cell_Count <= S'Length and then Byte_Count <= Pool'Length,
     Post => Cell_Count <= S'Length and then Byte_Count <= Pool'Length and then (if Ok then Ok'Old);

   procedure Add_Section
     (File        : Bytes;
      Desc_At     : Near;
      Names_At    : Near;
      Is_Heap     : Boolean;
      S           : in out Store;
      Cell_Count  : in out Offset;
      Pool        : in out Bytes;
      Byte_Count  : in out Offset;
      Kids        : in out Store;
      Counts      : in out Heaps.Tally;
      Gate        : Boolean;
      Run_Start   : out Offset;
      Sec_Rel     : out Word_Value;
      Name_Offset : out Word_Value;
      Data_End    : in out Near;
      Ok          : in out Boolean)
   is
      Id : Word_Value;
      Word16 : Word_Value;
      Body_Length : Word_Value;
      Name_Length : Offset;
      Start : U32;
      Content : Cell;
   begin
      Run_Start := Cell_Count;
      Read (File, Desc_At + Word_At (Id_Word), Id, Ok);
      Read (File, Desc_At + Word_At (Name_Offset_Word), Name_Offset, Ok);
      Read (File, Desc_At + Word_At (Sec_Rel_Word), Sec_Rel, Ok);
      Read (File, Desc_At + Word_At (Last_Word), Word16, Ok);
      Read (File, Header_Size + Sec_Rel, Body_Length, Ok);
      if not Ok then
         return;
      end if;
      Data_End := Offset'Max (Data_End, Header_Size + Sec_Rel + Word_Size + Body_Length);
      if not Within (File, Header_Size + Sec_Rel + Word_Size, Body_Length) then
         Ok := False;
         return;
      end if;
      if Is_Heap then
         Heaps.Decode_Body
           (File,
            Header_Size + Sec_Rel + Word_Size,
            Body_Length,
            S,
            Cell_Count,
            Pool,
            Byte_Count,
            Kids,
            Content,
            Counts,
            Gate,
            Ok);
      else
         Append_Bytes (File, Header_Size + Sec_Rel + Word_Size, Body_Length, Pool, Byte_Count, Start, Ok);
         Content := Bytes_Cell (Opaque, 0, Start, Body_Length);
      end if;
      Run_Start := Cell_Count;
      Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Id)), Ok);
      Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Word16)), Ok);
      Append (S, Cell_Count, Content, Ok);
      if U32 (Name_Offset) /= Unnamed then
         if not Within (File, Names_At + Name_Offset, 1) then
            Ok := False;
            return;
         end if;
         Name_Length := Offset (File (Names_At + Name_Offset));
         Append_Bytes (File, Names_At + Name_Offset + 1, Name_Length, Pool, Byte_Count, Start, Ok);
         Append (S, Cell_Count, Bytes_Cell (Text, Prefix'Pos (Pascal), Start, Name_Length), Ok);
      end if;
   end Add_Section;

   procedure Add_Sections
     (File          : Bytes;
      List_At       : Near;
      Names_At      : Near;
      Block_Total   : Offset;
      Capacity      : Offset;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Pool          : in out Bytes;
      Byte_Count    : in out Offset;
      Kids          : in out Store;
      Counts        : in out Heaps.Tally;
      Gate          : Boolean;
      Runs          : in out Words;
      Sec_Rels      : in out Words;
      Name_Offsets  : in out Words;
      Section_Total : out Offset;
      Data_End      : out Near;
      Ok            : in out Boolean)
   with
     Pre  =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then Block_Total in 1 .. Max_Word
       and then Capacity <= Runs'Length
       and then Capacity <= Sec_Rels'Length
       and then Capacity <= Name_Offsets'Length
       and then Capacity <= U32_Last,
     Post =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then Section_Total <= Capacity
       and then (if Ok then Ok'Old);

   procedure Add_Sections
     (File          : Bytes;
      List_At       : Near;
      Names_At      : Near;
      Block_Total   : Offset;
      Capacity      : Offset;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Pool          : in out Bytes;
      Byte_Count    : in out Offset;
      Kids          : in out Store;
      Counts        : in out Heaps.Tally;
      Gate          : Boolean;
      Runs          : in out Words;
      Sec_Rels      : in out Words;
      Name_Offsets  : in out Words;
      Section_Total : out Offset;
      Data_End      : out Near;
      Ok            : in out Boolean)
   is
      Entry_At : Offset;
      Tag : Word_Value;
      Last_Section : Word_Value;
      Desc_Rel : Word_Value;
      Sec_Rel : Word_Value;
      Name_Offset : Word_Value;
      Run_Start : Offset;
   begin
      Section_Total := 0;
      Data_End := Header_Size;
      for Bk in 0 .. Block_Total - 1 loop
         Entry_At := List_At + Word_Size + Entry_Size * Bk;
         if Entry_At > Near'Last - Entry_Size then
            Ok := False;
            return;
         end if;
         Read (File, Entry_At, Tag, Ok);
         Read (File, Entry_At + Entry_Count_At, Last_Section, Ok);
         Read (File, Entry_At + Entry_Rel_At, Desc_Rel, Ok);
         if not Ok or else Last_Section >= Capacity - Section_Total or else List_At + Desc_Rel > Near'Last / 2 then
            Ok := False;
            return;
         end if;
         for I in 0 .. Last_Section loop
            if List_At + Desc_Rel + Descriptor_Size * I > Near'Last - Descriptor_Size then
               Ok := False;
               return;
            end if;
            Add_Section
              (File,
               List_At + Desc_Rel + Descriptor_Size * I,
               Names_At,
               Tag in Block_Diagram_Heap | Front_Panel_Heap,
               S,
               Cell_Count,
               Pool,
               Byte_Count,
               Kids,
               Counts,
               Gate,
               Run_Start,
               Sec_Rel,
               Name_Offset,
               Data_End,
               Ok);
            if not Ok then
               return;
            end if;
            Runs (Section_Total) := U64 (Run_Start);
            Sec_Rels (Section_Total) := U64 (Sec_Rel);
            Name_Offsets (Section_Total) := U64 (Name_Offset);
            Section_Total := Section_Total + 1;
            pragma Loop_Invariant (Section_Total <= Capacity);
            pragma Loop_Invariant (Section_Total - Section_Total'Loop_Entry = I + 1);
            pragma Loop_Invariant (Cell_Count <= S'Length and then Byte_Count <= Pool'Length);
            pragma Loop_Invariant (Ok);
         end loop;
         pragma Loop_Invariant (Section_Total <= Capacity);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Byte_Count <= Pool'Length);
         pragma Loop_Invariant (Ok);
      end loop;
   end Add_Sections;

   procedure Add_Section_Cells
     (Name_Offsets  : Words;
      Runs          : Words;
      Section_Total : Offset;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Ok            : in out Boolean)
   with
     Pre  => Cell_Count <= S'Length and then Section_Total <= Name_Offsets'Length and then Section_Total <= Runs'Length,
     Post => Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Old and then (if Ok then Ok'Old);

   procedure Add_Section_Cells
     (Name_Offsets  : Words;
      Runs          : Words;
      Section_Total : Offset;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Ok            : in out Boolean)
   is
   begin
      for K in 0 .. Section_Total - 1 loop
         if Runs (K) > U32_Last then
            Ok := False;
            return;
         end if;
         Append
           (S,
            Cell_Count,
            Run_Cell
              (Section, Offset (Runs (K)), (if U32'Mod (Name_Offsets (K)) /= Unnamed then Named_Arity else Plain_Arity)),
            Ok);
         if not Ok then
            return;
         end if;
         pragma Loop_Invariant (Cell_Count <= S'Length and then Ok);
         pragma Loop_Invariant (Cell_Count >= Cell_Count'Loop_Entry);
      end loop;
   end Add_Section_Cells;

   procedure Add_Blocks
     (File        : Bytes;
      List_At     : Near;
      Block_Total : Offset;
      S           : in out Store;
      Cell_Count  : in out Offset;
      Ok          : in out Boolean)
   with
     Pre  => Cell_Count <= S'Length and then Block_Total <= Max_Word,
     Post => Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Old and then (if Ok then Ok'Old);

   procedure Add_Blocks
     (File        : Bytes;
      List_At     : Near;
      Block_Total : Offset;
      S           : in out Store;
      Cell_Count  : in out Offset;
      Ok          : in out Boolean)
   is
      Entry_At : Offset;
      Tag : Word_Value;
      Last_Section : Word_Value;
   begin
      for Bk in 0 .. Block_Total - 1 loop
         Entry_At := List_At + Word_Size + Entry_Size * Bk;
         Read (File, Entry_At, Tag, Ok);
         Read (File, Entry_At + Entry_Count_At, Last_Section, Ok);
         if not Ok or else Last_Section = U32_Last then
            Ok := False;
            return;
         end if;
         Append (S, Cell_Count, Run_Cell (Block, Tag, Last_Section + 1), Ok);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Cell_Count >= Cell_Count'Loop_Entry);
         pragma Loop_Invariant (if Ok then Ok'Loop_Entry);
      end loop;
   end Add_Blocks;

   procedure Add_Data_Order
     (Sec_Rels      : Words;
      Section_Total : Offset;
      Order         : in out Words;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Base          : out Offset;
      Length        : out Offset;
      Ok            : in out Boolean)
   with
     Pre  =>
       Cell_Count <= S'Length
       and then Section_Total <= Order'Length
       and then Section_Total <= Sec_Rels'Length
       and then Section_Total <= U32_Last,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then Base <= Cell_Count
       and then Length <= U32_Last
       and then (if Ok then Ok'Old);

   procedure Add_Data_Order
     (Sec_Rels      : Words;
      Section_Total : Offset;
      Order         : in out Words;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Base          : out Offset;
      Length        : out Offset;
      Ok            : in out Boolean)
   is
      Identity : Boolean := True;
   begin
      Base := 0;
      Length := 0;
      for J in 0 .. Section_Total - 1 loop
         Order (J) := U64 (J);
         pragma Loop_Invariant (for all U in 0 .. J => Order (U) < U64 (Section_Total));
      end loop;
      Sort (Order, Section_Total, Sec_Rels, Section_Total);
      for J in 0 .. Section_Total - 1 loop
         if Order (J) /= U64 (J) then
            Identity := False;
         end if;
      end loop;
      if Identity then
         return;
      end if;
      Base := Cell_Count;
      Length := Section_Total;
      for J in 0 .. Section_Total - 1 loop
         Append (S, Cell_Count, Int_Cell (Be32_Word, U32'Mod (Order (J))), Ok);
         pragma Loop_Invariant (Cell_Count <= S'Length and then Base <= Cell_Count);
         pragma Loop_Invariant (if Ok then Ok'Loop_Entry);
      end loop;
   end Add_Data_Order;

   procedure Add_Name_Order
     (Name_Offsets  : Words;
      Section_Total : Offset;
      Order         : in out Words;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Base          : out Offset;
      Length        : out Offset;
      Ok            : in out Boolean)
   with
     Pre  =>
       Cell_Count <= S'Length
       and then Section_Total <= Order'Length
       and then Section_Total <= Name_Offsets'Length
       and then Section_Total <= U32_Last,
     Post =>
       Cell_Count <= S'Length
       and then Cell_Count >= Cell_Count'Old
       and then Base <= Cell_Count
       and then Length <= U32_Last
       and then (if Ok then Ok'Old);

   procedure Add_Name_Order
     (Name_Offsets  : Words;
      Section_Total : Offset;
      Order         : in out Words;
      S             : in out Store;
      Cell_Count    : in out Offset;
      Base          : out Offset;
      Length        : out Offset;
      Ok            : in out Boolean)
   is
      Named_Total : Offset := 0;
      Next_Named : Offset := 0;
      Identity : Boolean := True;
   begin
      Base := 0;
      Length := 0;
      for K in 0 .. Section_Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed then
            Order (Named_Total) := U64 (K);
            Named_Total := Named_Total + 1;
         end if;
         pragma Loop_Invariant (Named_Total <= K + 1);
         pragma Loop_Invariant (for all U in 0 .. Named_Total - 1 => Order (U) < U64 (Section_Total));
      end loop;
      Sort (Order, Named_Total, Name_Offsets, Section_Total);
      for K in 0 .. Section_Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed and then Next_Named < Named_Total then
            if Order (Next_Named) /= U64 (K) then
               Identity := False;
            end if;
            Next_Named := Next_Named + 1;
         end if;
         pragma Loop_Invariant (Next_Named <= Named_Total);
      end loop;
      if Identity then
         return;
      end if;
      Base := Cell_Count;
      Length := Section_Total;
      Next_Named := 0;
      for K in 0 .. Section_Total - 1 loop
         if U32'Mod (Name_Offsets (K)) /= Unnamed and then Next_Named < Named_Total then
            Append (S, Cell_Count, Int_Cell (Be32_Word, U32'Mod (Order (Next_Named))), Ok);
            Next_Named := Next_Named + 1;
         else
            Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (K)), Ok);
         end if;
         pragma Loop_Invariant (Next_Named <= Named_Total and then Cell_Count <= S'Length and then Base <= Cell_Count);
         pragma Loop_Invariant (if Ok then Ok'Loop_Entry);
      end loop;
   end Add_Name_Order;

   procedure Read_Deviations
     (File       : Bytes;
      Info       : Word_Value;
      Data_End   : Near;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Copy       : out Cell;
      Gap_Cell   : out Cell;
      Tail       : out Cell;
      Ok         : in out Boolean)
   with
     Pre  => Byte_Count <= Pool'Length,
     Post => Byte_Count <= Pool'Length and then (if Ok then Ok'Old);

   procedure Read_Deviations
     (File       : Bytes;
      Info       : Word_Value;
      Data_End   : Near;
      Pool       : in out Bytes;
      Byte_Count : in out Offset;
      Copy       : out Cell;
      Gap_Cell   : out Cell;
      Tail       : out Cell;
      Ok         : in out Boolean)
   is
      Info_Size : Word_Value;
      Start : U32;
   begin
      Copy := Empty_Cell;
      Gap_Cell := Empty_Cell;
      Tail := Empty_Cell;
      Read (File, Info_Size_At, Info_Size, Ok);
      if not Ok or else not Within (File, Info, Info_Size) or else not Within (File, Info, Header_Size)
        or else Info < Data_End
      then
         Ok := False;
         return;
      end if;
      if Info + Info_Size < File'Length then
         if File'Length - Info - Info_Size > U32_Last then
            Ok := False;
            return;
         end if;
         Append_Bytes (File, Info + Info_Size, File'Length - Info - Info_Size, Pool, Byte_Count, Start, Ok);
         Tail := Bytes_Cell (Opaque, 0, Start, File'Length - Info - Info_Size);
      end if;
      if File (Info .. Info + Header_Size - 1) /= File (0 .. Header_Size - 1) then
         Append_Bytes (File, Info, Header_Size, Pool, Byte_Count, Start, Ok);
         Copy := (K => Code (Typed_Array), Lead => Word_Size, Tag => Byte_Order'Pos (Big), A => Start, B => Header_Size);
      end if;
      if Info - Data_End /= Pad (Data_End) then
         Gap_Cell := Int_Cell (Be32_Word, U32 (Info - Data_End));
      end if;
   end Read_Deviations;

   procedure Decode
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Gate         : Boolean;
      Root         : out Position;
      Ok           : out Boolean)
   is
      Capacity : constant Offset :=
        Offset'Min (Order'Length, Offset'Min (Sec_Rels'Length, Offset'Min (Name_Offsets'Length, U32_Last)));
      Info : Word_Value;
      List_Rel : Word_Value;
      Names_Rel : Word_Value;
      Last_Block : Word_Value;
      Block_Total : Offset;
      Reserved : array (Image_Part range Reserved_0 .. Reserved_2) of Word_Value := [others => 0];
      Section_Total : Offset;
      Data_End : Near;
      Section_Base : Offset;
      Block_Base : Offset;
      Data_Base : Offset;
      Data_Length : Offset;
      Name_Base : Offset;
      Name_Length : Offset;
      Copy : Cell;
      Gap_Cell : Cell;
      Tail : Cell;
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
      Read (File, Info + Reserved_0_At, Reserved (Reserved_0), Ok);
      Read (File, Info + Reserved_1_At, Reserved (Reserved_1), Ok);
      Read (File, Info + Reserved_2_At, Reserved (Reserved_2), Ok);
      Read (File, Info + List_Rel, Last_Block, Ok);
      if not Ok or else Last_Block >= File'Length / Entry_Size or else Last_Block = Max_Word then
         Ok := False;
         return;
      end if;
      Block_Total := Last_Block + 1;
      Add_Sections
        (File,
         Info + List_Rel,
         Info + Names_Rel,
         Block_Total,
         Capacity,
         S,
         Cell_Count,
         Pool,
         Byte_Count,
         Kids,
         Counts,
         Gate,
         Order,
         Sec_Rels,
         Name_Offsets,
         Section_Total,
         Data_End,
         Ok);
      if not Ok or else Cell_Count > U32_Last then
         Ok := False;
         return;
      end if;
      Section_Base := Cell_Count;
      Add_Section_Cells (Name_Offsets, Order, Section_Total, S, Cell_Count, Ok);
      Block_Base := Cell_Count;
      Add_Blocks (File, Info + List_Rel, Block_Total, S, Cell_Count, Ok);
      Add_Data_Order (Sec_Rels, Section_Total, Order, S, Cell_Count, Data_Base, Data_Length, Ok);
      Add_Name_Order (Name_Offsets, Section_Total, Order, S, Cell_Count, Name_Base, Name_Length, Ok);
      Read_Deviations (File, Info, Data_End, Pool, Byte_Count, Copy, Gap_Cell, Tail, Ok);
      if not Ok
        or else Cell_Count > U32_Last
        or else Block_Base > U32_Last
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
      for P in Reserved'Range loop
         Append (S, Cell_Count, Int_Cell (Be32_Word, U32 (Reserved (P))), Ok);
         pragma Loop_Invariant (Cell_Count <= S'Length);
      end loop;
      Append (S, Cell_Count, Run_Cell (List, Name_Base, Name_Length), Ok);
      Append (S, Cell_Count, Run_Cell (List, Data_Base, Data_Length), Ok);
      Append (S, Cell_Count, Run_Cell (List, Block_Base, Block_Total), Ok);
      Append (S, Cell_Count, Run_Cell (List, Section_Base, Section_Total), Ok);
      Append (S, Cell_Count, Copy, Ok);
      Append (S, Cell_Count, Gap_Cell, Ok);
      Append (S, Cell_Count, Tail, Ok);
      Append (S, Cell_Count, Run_Cell (Image, Image_Base, Image_Arity), Ok);
      if not Ok or else Cell_Count = 0 then
         Ok := False;
         return;
      end if;
      Root := Cell_Count - 1;
   end Decode;

   procedure Attempt
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Scratch      : in out Bytes;
      Gate         : Boolean;
      Root         : out Position;
      Result       : out Status)
   with
     Pre  => Scratch'Length = File'Length,
     Post =>
       Cell_Count <= S'Length
       and then Byte_Count <= Pool'Length
       and then
         (if Result = Ok
          then
            Root < Cell_Count
            and then Image_Encodes (S (0 .. Cell_Count - 1), Pool (0 .. Byte_Count - 1), Root, File)
            and then Sec_Rels'Length >= Section_Count (S (0 .. Cell_Count - 1), Root)
            and then Name_Offsets'Length >= Section_Count (S (0 .. Cell_Count - 1), Root));

   procedure Attempt
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Scratch      : in out Bytes;
      Gate         : Boolean;
      Root         : out Position;
      Result       : out Status)
   is
      Decoded : Boolean;
   begin
      Decode (File, S, Cell_Count, Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids, Counts, Gate, Root, Decoded);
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
   end Attempt;

   procedure Parse
     (File         : Bytes;
      S            : in out Store;
      Cell_Count   : out Offset;
      Pool         : in out Bytes;
      Byte_Count   : out Offset;
      Order        : in out Words;
      Sec_Rels     : in out Words;
      Name_Offsets : in out Words;
      Kids         : in out Store;
      Counts       : in out Heaps.Tally;
      Scratch      : in out Bytes;
      Root         : out Position;
      Result       : out Status)
   is
      Before : constant Heaps.Tally := Counts;
   begin
      Attempt
        (File, S, Cell_Count, Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids, Counts, Scratch, False, Root, Result);
      if Result /= Ok then
         Counts := Before;
         Attempt
           (File, S, Cell_Count, Pool, Byte_Count, Order, Sec_Rels, Name_Offsets, Kids, Counts, Scratch, True, Root, Result);
      end if;
   end Parse;

end Lw.Images.Reader;
