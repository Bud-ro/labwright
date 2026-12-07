with Lw.Rows;           use Lw.Rows;
with Lw.Build;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Read with
  Pure,
  Always_Terminates
is

   use type Build.Status;

   procedure Read
     (Image           : Byte_Array;
      Wrap            : Wrapper;
      File            : out Rows.File_Row;
      Sections        : in out Section_Array;
      Stored_At       : in out U32_Array;
      Stored_Len      : in out U32_Array;
      Sec_Rel         : in out U32_Array;
      Name_At         : in out U32_Array;
      Order           : in out U32_Array;
      Key             : in out U64_Array;
      Deviations      : in out Deviation_Array;
      Deviation_Count : in out Length;
      Pool            : in out Byte_Array;
      Pool_Len        : in out Length;
      Files           : out File_Devs;
      Gap             : in out U32_Array;
      Word8           : in out U32_Array;
      Word16          : in out U32_Array;
      By_Name         : in out U32_Array;
      Firsts          : in out U32_Array;
      F               : out Frame;
      State           : out Build.Status)
   with
     Pre  => Image'First = 0 and then Sections'First = 0 and then Stored_At'First = 0 and then Stored_Len'First = 0
       and then Sec_Rel'First = 0 and then Name_At'First = 0 and then Order'First = 0 and then Key'First = 0
       and then Deviations'First = 0 and then Pool'First = 0 and then Gap'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then By_Name'First = 0 and then Firsts'First = 0
       and then Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length,
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
       and then (if State = Build.Ok then
                   Container_Encodes
                     (File, Sections, Deviations (0 .. Deviation_Count - 1), Pool (0 .. Pool_Len - 1), Files, Gap,
                      Word8, Word16, Order, By_Name, Firsts, Sec_Rel, Stored_Len, Name_At, F, Image)
                   and then Bodies_At (Sections, Sec_Rel, Stored_Len, Image, Stored_At, Image));

end Lw.Container_Read;
