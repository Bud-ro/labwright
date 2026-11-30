with Lw.Envelope;
with Lw.Zlib;

package body Lw.Inflate is

   use Lw.Tables;

   procedure Inflate_One
     (File     : Bytes;
      Row      : in out Section_Row;
      Inflated : in out Bytes;
      Budget   : in out Offset;
      Used     : in out Offset;
      Result   : out Tables.Status)
   with
     Pre  =>
       Container.Stored_In_File (Row, File'Length)
       and then Used <= Inflated'Length
       and then Used <= Max_Inflated_Bytes,
     Post =>
       Used >= Used'Old
       and then Used <= Inflated'Length
       and then Used <= Max_Inflated_Bytes
       and then Section_In_Bounds (Row, File'Length, Used)
   is
      Stored_At : constant Offset := Offset (Row.Stored_At);
      Stored    : constant Offset := Offset (Row.Stored_Len);
      Declared  : constant Optional_Offset := Envelope.Declared_Length (File, Stored_At, Stored);
      Produced  : I64;
   begin
      Result := Ok;
      Row.Body_At := Row.Stored_At;
      Row.Body_Len := Row.Stored_Len;
      Row.Compressed := 0;
      if Declared = None
        or else Stored > Budget
        or else Declared > Max_Inflated_Bytes - Used
        or else Declared > Inflated'Length - Used
      then
         return;
      end if;
      Budget := Budget - Stored;
      Zlib.Inflate
        (File, Stored_At + Envelope.Stream_At, Stored - Envelope.Stream_At, Inflated, Used, Declared, Produced);
      if Produced = Zlib.Out_Of_Memory then
         Result := Out_Of_Memory;
      elsif Produced = Declared then
         Row.Body_At := U32 (Used);
         Row.Body_Len := U32 (Declared);
         Row.Compressed := 1;
         Used := Used + Declared;
      end if;
   end Inflate_One;

   procedure Grow
     (Rows : Container.Section_Table; Count : Offset; File_Length : Offset; Smaller : Offset; Larger : Offset)
   with
     Ghost,
     Pre  => Smaller <= Larger and then Rows_In_Bounds (Rows, Count, File_Length, Smaller),
     Post => Rows_In_Bounds (Rows, Count, File_Length, Larger)
   is
   begin
      null;
   end Grow;

   procedure Inflate_Sections
     (File     : Bytes;
      Rows     : in out Container.Section_Table;
      Inflated : in out Bytes;
      Used     : out Offset;
      Result   : out Tables.Status)
   is
      Budget   : Offset := File'Length;
      Row      : Section_Row;
      Previous : Offset with Ghost;
   begin
      Used := 0;
      Result := Ok;
      for I in Rows'Range loop
         pragma Loop_Invariant (Used <= Inflated'Length and then Used <= Max_Inflated_Bytes);
         pragma Loop_Invariant (Rows_In_Bounds (Rows, I, File'Length, Used));
         pragma Loop_Invariant (for all J in I .. Rows'Last => Container.Stored_In_File (Rows (J), File'Length));
         Previous := Used;
         Row := Rows (I);
         Inflate_One (File, Row, Inflated, Budget, Used, Result);
         Grow (Rows, I, File'Length, Previous, Used);
         Rows (I) := Row;
         if Result /= Ok then
            return;
         end if;
      end loop;
   end Inflate_Sections;

end Lw.Inflate;
