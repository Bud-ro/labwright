with Lw.Rows;           use Lw.Rows;
with Lw.Build;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Read with
  Pure,
  Always_Terminates
is

   use type Build.Status;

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
      Files           : out File_Devs;
      Gap             : in out Words;
      Word8           : in out Words;
      Word16          : in out Words;
      By_Name         : in out Words;
      Firsts          : in out Words;
      F               : out Frame;
      State           : out Build.Status)
   with
     Pre  => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length,
     Post => Deviation_Count <= Deviations'Length and then Pool_Len <= Pool'Length
       and then (if State = Build.Ok then
                   Container_Encodes
                     (File, Sections, Deviations (0 .. Deviation_Count - 1), Pool (0 .. Pool_Len - 1), Files, Gap,
                      Word8, Word16, Order, By_Name, Firsts, Sec_Rel, Stored_Len, Name_At, F, Image)
                   and then Bodies_At (Sections, Sec_Rel, Stored_Len, Image, Stored_At, Image));

end Lw.Container_Read;
