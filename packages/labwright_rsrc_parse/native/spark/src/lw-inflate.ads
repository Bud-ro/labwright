with Lw.Container;
with Lw.Tables;

package Lw.Inflate with
  Always_Terminates
is

   use type Lw.Tables.Status;

   function Section_In_Bounds
     (Row : Tables.Section_Row; File_Length : Offset; Inflated_Length : Offset) return Boolean
   is (Container.Stored_In_File (Row, File_Length)
       and then
         (if Row.Compressed /= 0
          then
            Offset (Row.Body_At) <= Inflated_Length
            and then Offset (Row.Body_Len) <= Inflated_Length - Offset (Row.Body_At)
          else Row.Body_At = Row.Stored_At and then Row.Body_Len = Row.Stored_Len));

   function Rows_In_Bounds
     (Rows : Container.Section_Table; Count : Offset; File_Length : Offset; Inflated_Length : Offset) return Boolean
   is (for all I in Rows'Range => (if I < Count then Section_In_Bounds (Rows (I), File_Length, Inflated_Length)));

   procedure Inflate_Sections
     (File     : Bytes;
      Rows     : in out Container.Section_Table;
      Inflated : in out Bytes;
      Used     : out Offset;
      Result   : out Tables.Status)
   with
     Pre  => Container.Rows_Stored (Rows, Rows'Length, File'Length),
     Post =>
       Used <= Inflated'Length
       and then Used <= Tables.Max_Inflated_Bytes
       and then (if Result = Tables.Ok then Rows_In_Bounds (Rows, Rows'Length, File'Length, Used));

end Lw.Inflate;
