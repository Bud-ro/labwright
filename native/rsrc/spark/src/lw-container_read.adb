with Lw.Container;
with Lw.Container_Layout;

package body Lw.Container_Read is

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
   is
      N     : Big;
      Ok    : Boolean;
      Large : Boolean;
   begin
      Files := [others => None];
      F := (Lead => 0, Info => 0, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      Container.Read
        (Image, Wrap, File, Sections, Stored_At, Stored_Len, Sec_Rel, Name_At, Order, Key, Deviations,
         Deviation_Count, Pool, Pool_Len, State);
      if State /= Build.Ok then
         return;
      end if;
      N := Sections'Length;
      if N > Stored_At'Length or else N > Stored_Len'Length or else N > Sec_Rel'Length or else N > Name_At'Length
        or else N > Order'Length or else N > Gap'Length or else N > Word8'Length or else N > Word16'Length
        or else N > By_Name'Length or else N >= Firsts'Length
      then
         State := Build.No_Room;
         return;
      end if;
      Container_Layout.Lay_Out
        (Sections, Deviations (0 .. Deviation_Count - 1), Pool (0 .. Pool_Len - 1), Stored_Len, Files, Gap, Word8,
         Word16, Order, By_Name, Firsts, Sec_Rel, Name_At, F, Large, Ok);
      if not Ok then
         State := (if Large then Build.Too_Large else Build.Not_Rsrc);
         return;
      end if;
      if not (for all R in 0 .. N - 1 =>
                Big (Stored_At (R)) = Start_Of (Sec_Rel, R) + Container.Word
                and then Fits (Image'Length, Big (Stored_At (R)), Big (Stored_Len (R))))
      then
         State := Build.Not_Rsrc;
         return;
      end if;
      if not Container_Layout.Image_Holds
          (File, Sections, Deviations (0 .. Deviation_Count - 1), Pool (0 .. Pool_Len - 1), Files, Gap, Word8, Word16,
           Order, By_Name, Firsts, Sec_Rel, Stored_Len, Name_At, F, Image)
      then
         State := Build.Not_Rsrc;
      end if;
   end Read;

end Lw.Container_Read;
