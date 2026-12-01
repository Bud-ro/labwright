with Lw.Envelope;
with Lw.Records;

package body Lw.Container is

   use Lw.Octets;
   use Lw.Tables;

   Magic : constant array (Offset range 0 .. Magic_Length - 1) of U8 :=
     [Character'Pos ('R'), Character'Pos ('S'), Character'Pos ('R'), Character'Pos ('C'), 16#0d#, 16#0a#];

   function Has_Magic (File : Bytes; At_Offset : Offset) return Boolean is
     (for all I in Magic'Range => File (At_Offset + I) = Magic (I));

   function Names_At (File : Bytes; Info_Offset : Offset) return Optional_Offset with
     Pre  => File'Length <= Max_File_Bytes and then Info_Offset <= U32_Last,
     Post => Names_At'Result <= Max_Names_At
   is
      Rel : Offset;
   begin
      if Info_Offset > File'Length - Min_Block_List_Rel then
         return None;
      end if;
      Rel := Word (File, Info_Offset + Name_Table_Rel_At);
      return (if Rel >= Min_Block_List_Rel then Info_Offset + Rel else None);
   end Names_At;

   procedure Read_Header (File : Bytes; H : out Header; Result : out Tables.Status; Detail : out U64) is
      Length : constant Offset := File'Length;
   begin
      H := (Names_At => None, others => 0);
      Detail := 0;
      if Length > Max_File_Bytes then
         Result := Too_Large;
         return;
      end if;
      if Length < Header_Size then
         Result := Too_Small;
         return;
      end if;
      if not Has_Magic (File, 0) then
         Result := Bad_Magic;
         return;
      end if;
      H.Info_Offset := Word (File, Info_Offset_At);
      H.Data_Offset := Word (File, Data_Offset_At);
      H.Data_Size := Word (File, Data_Size_At);
      if H.Info_Offset > Length - Name_Table_Rel_At then
         Detail := U64 (H.Info_Offset);
         Result := Info_Offset_Out_Of_Range;
         return;
      end if;
      H.Count_Pos := H.Info_Offset + Word (File, H.Info_Offset + Block_List_Rel_At);
      if H.Count_Pos > Length - Word_Size then
         Detail := U64 (H.Count_Pos);
         Result := Truncated_Word;
         return;
      end if;
      H.Count := Word (File, H.Count_Pos);
      if H.Count > Max_Block_Count then
         Detail := U64 (H.Count);
         Result := Implausible_Block_Count;
         return;
      end if;
      H.Entries := H.Count_Pos + Word_Size;
      H.Block_Count := Offset'Min (H.Count + 1, (Length - H.Entries) / Block_Entry_Size);
      H.Names_At := Names_At (File, H.Info_Offset);
      Result := Ok;
   end Read_Header;

   procedure Pascal_Span (File : Bytes; Start : Offset; Name_At : out Offset; Name_Length : out Offset) with
     Post => Name_Length <= Max_Pascal_Length and then Fits (File, Name_At, Name_Length)
   is
      Size : Offset;
   begin
      Name_At := 0;
      Name_Length := 0;
      if Start < File'Length then
         Size := Offset (File (Start));
         if Size <= File'Length - 1 - Start then
            Name_At := Start + 1;
            Name_Length := Size;
         end if;
      end if;
   end Pascal_Span;

   Empty_Section : constant Section_Row :=
     (Tag         => 0,
      Index       => 0,
      Section_Id  => 0,
      Name_Offset => Unnamed,
      Name_At     => 0,
      Name_Len    => 0,
      Word16      => 0,
      Sec_Rel     => 0,
      Stored_At   => 0,
      Stored_Len  => 0,
      Body_At     => 0,
      Body_Len    => 0,
      Compressed  => 0);

   type Section_Cursor is record
      Block   : Offset;
      Index   : Offset;
      Reads   : Offset;
      Yielded : Offset;
   end record;

   First_Section : constant Section_Cursor := (Block => 0, Index => 0, Reads => 0, Yielded => 0);

   function Valid_Cursor (File : Bytes; H : Header; Cursor : Section_Cursor) return Boolean is
     (Cursor.Block <= H.Block_Count
      and then Cursor.Index <= U32_Last + 1
      and then Cursor.Reads <= Max_Descriptor_Reads (File)
      and then Cursor.Yielded <= Cursor.Reads)
   with Pre => Valid_Header (File, H);

   function Follows (Next : Section_Cursor; Previous : Section_Cursor) return Boolean is
     (Next.Block > Previous.Block or else (Next.Block = Previous.Block and then Next.Index > Previous.Index));

   procedure Next_Section
     (File   : Bytes;
      H      : Header;
      Cursor : in out Section_Cursor;
      Row    : out Section_Row;
      Found  : out Boolean;
      Result : out Tables.Status;
      Detail : out U64)
   with
     Pre  => Valid_Header (File, H) and then Valid_Cursor (File, H, Cursor),
     Post =>
       Valid_Cursor (File, H, Cursor)
       and then
         (if Found
          then
            Result = Ok
            and then Stored_In_File (Row, File'Length)
            and then Named_In_File (Row, File'Length)
            and then Cursor.Yielded = Cursor.Yielded'Old + 1
            and then Follows (Cursor, Cursor'Old)
          else Cursor.Yielded = Cursor.Yielded'Old)
   is
      Length        : constant Offset := File'Length;
      Max_Reads     : constant Offset := Max_Descriptor_Reads (File);
      Entry_At      : Offset;
      Skip          : Boolean;
      Descriptor_At : Offset := 0;
      Index         : Offset;
      Sec_Rel       : U32;
      Name_Offset   : U32;
      Stored_At     : Offset;
      Stored        : Offset;
      Name_At       : Offset := 0;
      Name_Length   : Offset := 0;
   begin
      Row := Empty_Section;
      Found := False;
      Result := Ok;
      Detail := 0;
      while Cursor.Block < H.Block_Count loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor));
         pragma Loop_Invariant (Cursor.Yielded = Cursor.Yielded'Loop_Entry);
         pragma Loop_Invariant (Cursor = Cursor'Loop_Entry or else Follows (Cursor, Cursor'Loop_Entry));
         pragma Loop_Variant (Increases => Cursor.Block, Increases => Cursor.Index);
         Entry_At := H.Entries + Cursor.Block * Block_Entry_Size;
         Skip := not All_Printable (File, Entry_At + Block_Tag_At, Word_Size);
         if not Skip then
            Descriptor_At :=
              H.Count_Pos + Word (File, Entry_At + Block_Desc_Rel_At) + Cursor.Index * Descriptor_Size;
            Skip :=
              Cursor.Index > Word (File, Entry_At + Block_Section_Count_Minus1_At)
              or else Descriptor_At > Length - Descriptor_Size;
         end if;
         if Skip then
            Cursor.Block := Cursor.Block + 1;
            Cursor.Index := 0;
         else
            if Cursor.Reads = Max_Reads then
               Detail := U64 (Cursor.Reads + 1);
               Result := Too_Many_Descriptors;
               return;
            end if;
            Cursor.Reads := Cursor.Reads + 1;
            Index := Cursor.Index;
            Cursor.Index := Cursor.Index + 1;
            Sec_Rel := Be32 (File, Descriptor_At + Descriptor_Sec_Rel_At);
            Stored_At := H.Data_Offset + Offset (Sec_Rel);
            if Stored_At <= Length - Word_Size then
               Stored := Word (File, Stored_At);
               Stored_At := Stored_At + Word_Size;
               if Stored <= H.Data_Size and then Stored <= Length - Stored_At then
                  Name_Offset := Be32 (File, Descriptor_At + Descriptor_Name_Offset_At);
                  if Name_Offset /= Unnamed and then H.Names_At /= None then
                     Pascal_Span (File, H.Names_At + Offset (Name_Offset), Name_At, Name_Length);
                  end if;
                  Row :=
                    (Tag         => Be32 (File, Entry_At + Block_Tag_At),
                     Index       => U32 (Index),
                     Section_Id  => Records.To_I32 (Be32 (File, Descriptor_At + Descriptor_Section_Id_At)),
                     Name_Offset => Name_Offset,
                     Name_At     => U32 (Name_At),
                     Name_Len    => U32 (Name_Length),
                     Word16      => Be32 (File, Descriptor_At + Descriptor_Word16_At),
                     Sec_Rel     => Sec_Rel,
                     Stored_At   => U32 (Stored_At),
                     Stored_Len  => U32 (Stored),
                     Body_At     => U32 (Stored_At),
                     Body_Len    => U32 (Stored),
                     Compressed  => 0);
                  Cursor.Yielded := Cursor.Yielded + 1;
                  Found := True;
                  return;
               end if;
            end if;
         end if;
      end loop;
   end Next_Section;

   procedure Count_Sections
     (File : Bytes; H : Header; Count : out Offset; Declared : out Offset; Result : out Tables.Status; Detail : out U64)
   is
      Cursor   : Section_Cursor := First_Section;
      Row      : Section_Row;
      Found    : Boolean;
      Envelope : Optional_Offset;
   begin
      Declared := 0;
      loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor) and then Declared <= Max_Inflated_Bytes);
         pragma Loop_Variant (Increases => Cursor.Block, Increases => Cursor.Index);
         Next_Section (File, H, Cursor, Row, Found, Result, Detail);
         exit when not Found;
         Envelope := Lw.Envelope.Declared_Length (File, Offset (Row.Stored_At), Offset (Row.Stored_Len));
         if Envelope /= None then
            Declared := Declared + Offset'Min (Envelope, Max_Inflated_Bytes - Declared);
         end if;
      end loop;
      Count := Cursor.Yielded;
   end Count_Sections;

   procedure Store (Rows : in out Section_Table; At_Row : Offset; File_Length : Offset; Row : Section_Row) with
     Pre  =>
       Rows_Stored (Rows, At_Row, File_Length)
       and then Rows_Named (Rows, At_Row, File_Length)
       and then Stored_In_File (Row, File_Length)
       and then Named_In_File (Row, File_Length)
       and then At_Row < Max_Offset,
     Post => Rows_Stored (Rows, At_Row + 1, File_Length) and then Rows_Named (Rows, At_Row + 1, File_Length)
   is
   begin
      if At_Row < Rows'Length then
         Rows (At_Row) := Row;
      end if;
   end Store;

   procedure Read_Sections
     (File   : Bytes;
      H      : Header;
      Rows   : in out Section_Table;
      Count  : out Offset;
      Result : out Tables.Status;
      Detail : out U64)
   is
      Cursor : Section_Cursor := First_Section;
      Row    : Section_Row;
      Found  : Boolean;
   begin
      loop
         pragma Loop_Invariant (Valid_Cursor (File, H, Cursor));
         pragma Loop_Invariant (Rows_Stored (Rows, Cursor.Yielded, File'Length));
         pragma Loop_Invariant (Rows_Named (Rows, Cursor.Yielded, File'Length));
         pragma Loop_Variant (Increases => Cursor.Block, Increases => Cursor.Index);
         Next_Section (File, H, Cursor, Row, Found, Result, Detail);
         exit when not Found;
         Store (Rows, Cursor.Yielded - 1, File'Length, Row);
      end loop;
      Count := Cursor.Yielded;
   end Read_Sections;

   procedure Container_Name (File : Bytes; H : Header; Name_At : out Offset; Name_Length : out Offset) is
   begin
      if H.Names_At = None then
         Name_At := 0;
         Name_Length := 0;
      else
         Pascal_Span (File, H.Names_At, Name_At, Name_Length);
      end if;
   end Container_Name;

   procedure Read_Info_Layout (File : Bytes; L : out Info_Layout; Result : out Tables.Status; Detail : out U64) is
      Length        : constant Offset := File'Length;
      Info_At       : Offset;
      Info_Length   : Offset;
      Data_Offset   : Offset;
      Rel           : Offset;
      Stored_Count  : Offset;
      Block_Count   : Offset;
      Entries       : Offset;
      Descriptors   : Offset;
      Run_End       : Offset;
      Located       : Boolean := True;
      Block         : Offset := 0;
      Entry_At      : Offset;
      Section_Count : Offset;
   begin
      L := (others => 0);
      Detail := 0;
      if Length > Max_File_Bytes then
         Result := Too_Large;
         return;
      end if;
      if Length < Header_Size then
         Result := Too_Small;
         return;
      end if;
      if not Has_Magic (File, 0) then
         Result := Bad_Magic;
         return;
      end if;
      Info_At := Word (File, Info_Offset_At);
      Data_Offset := Word (File, Data_Offset_At);
      if Data_Offset < Header_Size or else Data_Offset > Info_At or else Info_At > Length then
         Result := Region_Order;
         return;
      end if;
      Info_Length := Length - Info_At;
      if Info_Length < Name_Table_Rel_At then
         Result := Info_Too_Small;
         return;
      end if;
      Rel := Word (File, Info_At + Block_List_Rel_At);
      if Rel < Name_Table_Rel_At or else Rel > Info_Length then
         Detail := U64 (Rel);
         Result := Implausible_Block_List_Rel;
         return;
      end if;
      if not Has_Magic (File, Info_At) then
         Result := Bad_Magic;
         return;
      end if;
      if Rel > Info_Length - Word_Size then
         Result := Block_List_Out_Of_Range;
         return;
      end if;
      Stored_Count := Word (File, Info_At + Rel);
      if Stored_Count > Max_Block_Count then
         Detail := U64 (Stored_Count);
         Result := Implausible_Block_Count;
         return;
      end if;
      Entries := Rel + Word_Size;
      Block_Count := Stored_Count + 1;
      Descriptors := Entries + Block_Count * Block_Entry_Size;
      if Descriptors > Info_Length then
         Result := Block_Entries_Out_Of_Range;
         return;
      end if;
      Run_End := Descriptors;
      while Located and then Block < Block_Count loop
         pragma Loop_Invariant (Run_End in Descriptors .. Info_Length);
         pragma Loop_Invariant ((Run_End - Descriptors) mod Descriptor_Size = 0);
         pragma Loop_Variant (Increases => Block);
         Entry_At := Info_At + Entries + Block * Block_Entry_Size;
         Section_Count := Word (File, Entry_At + Block_Section_Count_Minus1_At) + 1;
         if Rel + Word (File, Entry_At + Block_Desc_Rel_At) /= Run_End
           or else Section_Count * Descriptor_Size > Info_Length - Run_End
         then
            Located := False;
         else
            Run_End := Run_End + Section_Count * Descriptor_Size;
            Block := Block + 1;
         end if;
      end loop;
      if Located and then Rel = Min_Block_List_Rel and then Word (File, Info_At + Name_Table_Rel_At) /= Run_End then
         Located := False;
      end if;
      L :=
        (Info_At          => Info_At,
         Info_Length      => Info_Length,
         Data_Offset      => Data_Offset,
         Block_List_Rel   => Rel,
         Block_Count      => Block_Count,
         Descriptors_At   => Descriptors,
         Descriptor_Count => (if Located then (Run_End - Descriptors) / Descriptor_Size else 0));
      Result := Ok;
   end Read_Info_Layout;

end Lw.Container;
