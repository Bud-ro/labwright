with Lw.Octets; use Lw.Octets;
with Lw.Rules;  use Lw.Rules;
with Lw.Sorting;

package body Lw.Container is

   function Word_At (Image : Bytes; At_Offset : Big) return Big is (Big (Be32 (Image, At_Offset))) with
     Pre => Fits (Image'Length, At_Offset, Word), Post => Word_At'Result in 0 .. U32_Last;

   function Signed (Value : U32) return I32 is
     (if Value > U32 (I32'Last) then I32 (Big (Value) - 2 ** 32) else I32 (Value));

   type Reserved_Words is array (0 .. Reserved_Count - 1) of U32;

   Expected_Reserved : constant Reserved_Words := [0, 0, Reserved_Last_Value];

   procedure Measure (Image : Bytes; Shape : out Layout; State : out Status) is
      Len      : constant Big := Image'Length;
      Io       : Big;
      Size       : Big;
      Bc       : Big;
      At_Rel   : Big;
      N        : Big;
      Entry_At : Big;
      K        : Big;
   begin
      Shape := (others => 0);
      State := Not_Rsrc;
      if Len < Header_Len or else not Has_Magic (Image) then
         return;
      end if;
      if Word_At (Image, Data_Offset_At) /= Data_Offset then
         return;
      end if;
      Io := Word_At (Image, Info_Offset_At);
      Size := Word_At (Image, Info_Size_At);
      if Io < Data_Offset or else Io + Size > Len or else Size < Entries then
         return;
      end if;
      if Word_At (Image, Io + Block_List_Rel_At) /= Block_List then
         return;
      end if;
      Bc := Word_At (Image, Io + Block_List) + 1;
      if Entries + Bc * Entry_Size > Size then
         return;
      end if;
      At_Rel := Entries + Bc * Entry_Size;
      N := 0;
      for B in 0 .. Bc - 1 loop
         pragma Loop_Invariant (At_Rel <= Size and then N * Descriptor_Size <= At_Rel and then N >= B);
         Entry_At := Io + Entries + B * Entry_Size;
         if Block_List + Word_At (Image, Entry_At + Entry_Desc_Rel) /= At_Rel then
            return;
         end if;
         K := Word_At (Image, Entry_At + Entry_Count_Minus1) + 1;
         if K * Descriptor_Size > Size - At_Rel then
            return;
         end if;
         At_Rel := At_Rel + K * Descriptor_Size;
         N := N + K;
      end loop;
      if Word_At (Image, Io + Name_Table_Rel_At) /= At_Rel then
         return;
      end if;
      Shape :=
        (Info_Offset => Io, Info_Size => Size, Names_At => At_Rel, Block_Count => Bc, Section_Count => N);
      State := Ok;
   end Measure;

   procedure Check_Tags
     (Image : Bytes; Io : Big; Size : Big; Bc : Big; Order : in out Words; Key : in out Keys; State : in out Status)
   with
     Pre => Bc >= 1 and then Bc <= Order'Length and then Bc <= Key'Length and then Fits (Image'Length, Io, Size)
       and then Entries + Bc * Entry_Size <= Size
   is
   begin
      for B in 0 .. Bc - 1 loop
         pragma Loop_Invariant (for all J in 0 .. B - 1 => Big (Order (J)) = J);
         Key (B) := U64 (Be32 (Image, Io + Entries + B * Entry_Size + Entry_Tag));
         Order (B) := U32 (B);
      end loop;
      Sorting.Sort (Order (0 .. Bc - 1), Key (0 .. Bc - 1));
      for B in 1 .. Bc - 1 loop
         if Key (Big (Order (B))) = Key (Big (Order (B - 1))) then
            State := Not_Rsrc;
            return;
         end if;
      end loop;
   end Check_Tags;

   procedure Read_Descriptors
     (Image           : Bytes;
      Shape           : Layout;
      Sections        : in out Section_Table;
      Stored_At       : in out Words;
      Stored_Len      : in out Words;
      Sec_Rel         : in out Words;
      Name_At         : in out Words;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      State           : in out Status)
   with
     Pre  => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
       and then Fits (Image'Length, Shape.Info_Offset, Shape.Info_Size)
       and then Entries + Shape.Block_Count * Entry_Size <= Shape.Info_Size
       and then Shape.Info_Offset >= Data_Offset
       and then Sections'Length = Stored_At'Length and then Sections'Length = Stored_Len'Length
       and then Sections'Length = Sec_Rel'Length and then Sections'Length = Name_At'Length,
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
   is
      Io       : constant Big := Shape.Info_Offset;
      Size       : constant Big := Shape.Info_Size;
      Row      : Big := 0;
      Entry_At : Big;
      Tag      : U32;
      Count    : Big;
      First    : Big;
      D        : Big;
      Pos      : Big;
      Len      : Big;
   begin
      for B in 0 .. Shape.Block_Count - 1 loop
         pragma Loop_Invariant (Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length);
         pragma Loop_Invariant (Row in 0 .. Sections'Length);
         Entry_At := Io + Entries + B * Entry_Size;
         Tag := Be32 (Image, Entry_At + Entry_Tag);
         Count := Word_At (Image, Entry_At + Entry_Count_Minus1) + 1;
         First := Block_List + Word_At (Image, Entry_At + Entry_Desc_Rel);
         if Count > Sections'Length - Row then
            State := Not_Rsrc;
            return;
         end if;
         for K in 0 .. Count - 1 loop
            pragma Loop_Invariant (Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length);
            pragma Loop_Invariant (Row in 0 .. Sections'Length - 1 and then Row - K + Count <= Sections'Length);
            if First + K * Descriptor_Size + Descriptor_Size > Size then
               State := Not_Rsrc;
               return;
            end if;
            D := Io + First + K * Descriptor_Size;
            Sec_Rel (Row) := Be32 (Image, D + Descriptor_Sec_Rel);
            Name_At (Row) := Be32 (Image, D + Descriptor_Name_Offset);
            Pos := Data_Offset + Big (Sec_Rel (Row));
            if Pos + Word > Io then
               State := Not_Rsrc;
               return;
            end if;
            Len := Word_At (Image, Pos);
            if Pos + Word + Len > Io then
               State := Not_Rsrc;
               return;
            end if;
            Stored_At (Row) := U32 (Pos + Word);
            Stored_Len (Row) := U32 (Len);
            Sections (Row) :=
              (Tag        => Tag,
               Id         => Signed (Be32 (Image, D + Descriptor_Id)),
               Name       => Empty,
               Data_Order => 0,
               Name_Order => None,
               Compressed => 0,
               Body_Table => 0,
               Head       => 0);
            if Be32 (Image, D + Descriptor_Word8_At) /= 0 then
               Deviate
                 (Deviations, Deviation_Count, Pool, Pool_Len, Descriptor_Word8, U32 (Row), Image,
                  D + Descriptor_Word8_At, Word, State);
            end if;
            if Be32 (Image, D + Descriptor_Word16_At) /= 0 then
               Deviate
                 (Deviations, Deviation_Count, Pool, Pool_Len, Descriptor_Word16, U32 (Row), Image,
                  D + Descriptor_Word16_At, Word, State);
            end if;
            if State /= Ok then
               return;
            end if;
            Row := Row + 1;
         end loop;
      end loop;
      if Row /= Sections'Length then
         State := Not_Rsrc;
      end if;
   end Read_Descriptors;

   procedure Lay_Data
     (Image           : Bytes;
      Io              : Big;
      Sections        : in out Section_Table;
      Stored_At       : Words;
      Stored_Len      : Words;
      Sec_Rel         : Words;
      Order           : in out Words;
      Key             : in out Keys;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      State           : in out Status)
   with
     Pre  => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
       and then Io in Data_Offset .. Image'Length
       and then Sections'Length = Stored_At'Length and then Sections'Length = Stored_Len'Length
       and then Sections'Length = Sec_Rel'Length and then Sections'Length <= Order'Length
       and then Sections'Length <= Key'Length,
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
   is
      N      : constant Big := Sections'Length;
      Cursor : Big := Data_Offset;
      R      : Big;
      Pos    : Big;
      Ends   : Big;
      Next   : Big;
      Gap    : Big;
   begin
      if N = 0 then
         if Io /= Data_Offset then
            Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Data_Lead, 0, Image, Data_Offset,
                     Io - Data_Offset, State);
         end if;
         return;
      end if;
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (for all J in 0 .. I - 1 => Big (Order (J)) = J);
         Key (I) := U64 (Sec_Rel (I));
         Order (I) := U32 (I);
      end loop;
      Sorting.Sort (Order (0 .. N - 1), Key (0 .. N - 1));
      if Sec_Rel (Big (Order (0))) /= 0 then
         if Data_Offset + Big (Sec_Rel (Big (Order (0)))) > Io then
            State := Not_Rsrc;
            return;
         end if;
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Data_Lead, 0, Image, Data_Offset,
                  Big (Sec_Rel (Big (Order (0)))), State);
      end if;
      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length);
         pragma Loop_Invariant (Cursor >= Data_Offset);
         R := Big (Order (K));
         Pos := Data_Offset + Big (Sec_Rel (R));
         if Pos < Cursor then
            State := Not_Rsrc;
            return;
         end if;
         Sections (R).Data_Order := U32 (K);
         Ends := Big (Stored_At (R)) + Big (Stored_Len (R));
         Next := (if K + 1 < N then Data_Offset + Big (Sec_Rel (Big (Order (K + 1)))) else Io);
         if Next < Ends or else Next > Image'Length then
            State := Not_Rsrc;
            return;
         end if;
         Gap := Next - Ends;
         if Gap /= Pad_Len (Ends) or else not All_Zero (Image, Ends, Gap) then
            Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Section_Gap, U32 (R), Image, Ends, Gap, State);
         end if;
         if State /= Ok then
            return;
         end if;
         Cursor := Next;
      end loop;
   end Lay_Data;

   procedure Lay_Names
     (Image    : Bytes;
      Names_At : Big;
      Names_End : Big;
      Sections : in out Section_Table;
      Name_At  : Words;
      Order    : in out Words;
      Key      : in out Keys;
      Pool     : in out Bytes;
      Pool_Len : in out Length;
      State    : in out Status)
   with
     Pre  => Pool_Len <= Pool'Length and then 0 <= Names_At and then Names_At <= Names_End
       and then Names_End <= Image'Length
       and then Sections'Length = Name_At'Length and then Sections'Length <= Order'Length
       and then Sections'Length <= Key'Length,
     Post => Pool_Len <= Pool'Length
   is
      N       : constant Big := Sections'Length;
      Names   : constant Big := Names_End - Names_At;
      Named   : Big := 0;
      At_Name : Big := 0;
      R       : Big;
      Len     : Big;
      Held    : Span;
   begin
      for I in 0 .. N - 1 loop
         pragma Loop_Invariant (Named <= I and then (for all J in 0 .. Named - 1 => Big (Order (J)) < N));
         Key (I) := U64 (Name_At (I));
         if Name_At (I) /= Unnamed then
            Order (Named) := U32 (I);
            Named := Named + 1;
         end if;
      end loop;
      if Named > 0 then
         Sorting.Sort (Order (0 .. Named - 1), Key (0 .. N - 1));
      end if;
      for K in 0 .. Named - 1 loop
         pragma Loop_Invariant (Pool_Len <= Pool'Length and then At_Name in 0 .. Names);
         R := Big (Order (K));
         if Big (Name_At (R)) /= At_Name or else At_Name >= Names then
            State := Not_Rsrc;
            return;
         end if;
         Len := Big (Image (Names_At + At_Name));
         if At_Name + 1 + Len > Names then
            State := Not_Rsrc;
            return;
         end if;
         Add_Bytes (Pool, Pool_Len, Image, Names_At + At_Name + 1, Len, Held, State);
         if State /= Ok then
            return;
         end if;
         Sections (R).Name := Held;
         Sections (R).Name_Order := U32 (K);
         At_Name := At_Name + 1 + Len;
      end loop;
      if At_Name /= Names then
         State := Not_Rsrc;
      end if;
   end Lay_Names;

   procedure File_Deviations
     (Image           : Bytes;
      Io              : Big;
      Size              : Big;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      State           : in out Status)
   with
     Pre  => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
       and then Io >= Data_Offset and then Size >= Entries and then Fits (Image'Length, Io, Size),
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
   is
      Info_End : constant Big := Io + Size;
   begin
      if not Same (Image, Io, Image, 0, Header_Len) then
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Header_Copy, 0, Image, Io, Header_Len, State);
      end if;
      for I in Expected_Reserved'Range loop
         pragma Loop_Invariant (Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length);
         if Be32 (Image, Io + Reserved_At + Big (I) * Word) /= Expected_Reserved (I) then
            Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Rules.Reserved_Words, 0, Image, Io + Reserved_At,
                     Reserved_Len, State);
            exit;
         end if;
      end loop;
      if Word_At (Image, Data_Size_At) /= Io - Data_Offset then
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Data_Size, 0, Image, Data_Size_At, Word, State);
      end if;
      if Info_End < Image'Length then
         Deviate (Deviations, Deviation_Count, Pool, Pool_Len, Trailing_Bytes, 0, Image, Info_End,
                  Image'Length - Info_End, State);
      end if;
   end File_Deviations;

   procedure Read
     (Image           : Bytes;
      Wrap            : Wrapper;
      File            : out Rows.File_Row;
      Sections        : in out Section_Table;
      Stored_At       : in out Words;
      Stored_Len      : in out Words;
      Sec_Rel         : in out Words;
      Name_At         : in out Words;
      Order           : in out Words;
      Key             : in out Keys;
      Deviations      : in out Deviation_Table;
      Deviation_Count : in out Length;
      Pool            : in out Bytes;
      Pool_Len        : in out Length;
      State           : out Status)
   is
      Shape : Layout;
      N     : Big;
   begin
      File := (Kind => 0, Creator => 0, Format => 0, Wrapper => 0);
      Measure (Image, Shape, State);
      if State /= Ok then
         return;
      end if;
      N := Shape.Section_Count;
      if Sections'Length /= N or else Stored_At'Length /= N or else Stored_Len'Length /= N
        or else Sec_Rel'Length /= N or else Name_At'Length /= N or else Order'Length < N or else Key'Length < N
      then
         State := No_Room;
         return;
      end if;
      File :=
        (Kind    => Be32 (Image, Kind_At),
         Creator => Be32 (Image, Creator_At),
         Format  => Be16 (Image, Format_At),
         Wrapper => U16 (Wrapper'Pos (Wrap)));
      Check_Tags (Image, Shape.Info_Offset, Shape.Info_Size, Shape.Block_Count, Order, Key, State);
      if State /= Ok then
         return;
      end if;
      Read_Descriptors
        (Image, Shape, Sections, Stored_At, Stored_Len, Sec_Rel, Name_At, Deviations, Deviation_Count, Pool,
         Pool_Len, State);
      if State /= Ok then
         return;
      end if;
      Lay_Data
        (Image, Shape.Info_Offset, Sections, Stored_At, Stored_Len, Sec_Rel, Order, Key, Deviations,
         Deviation_Count, Pool, Pool_Len, State);
      if State /= Ok then
         return;
      end if;
      Lay_Names
        (Image, Shape.Info_Offset + Shape.Names_At, Shape.Info_Offset + Shape.Info_Size, Sections, Name_At, Order,
         Key, Pool, Pool_Len, State);
      if State /= Ok then
         return;
      end if;
      File_Deviations
        (Image, Shape.Info_Offset, Shape.Info_Size, Deviations, Deviation_Count, Pool, Pool_Len, State);
   end Read;

end Lw.Container;
